// SPDX-License-Identifier: GPL-3.0-or-later
#include "sharingfirewall.h"

#include <KLocalizedString>
#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QNetworkInterface>
#include <QSettings>
#include <QtConcurrentRun>
#include <chrono>
#include <utility>

namespace {
const QString firewall = QStringLiteral("org.fedoraproject.FirewallD1");
const QString manager = QStringLiteral("org.freedesktop.NetworkManager");
const QString timeoutKey = QStringLiteral("Sharing/firewallTimeoutMinutes");

bool validTimeoutMinutes(int minutes)
{
    return minutes == 1 || minutes == 5 || minutes == 10 || minutes == 15 || minutes == 30 || minutes == 60;
}

qint64 now()
{
    using namespace std::chrono;
    return duration_cast<seconds>(steady_clock::now().time_since_epoch()).count();
}

// Firewalld can request interaction independently of the message flag.
// Even read-only zone queries have their own Polkit actions.
bool authorized(bool interactive = false, const QString &action = QStringLiteral(".config"))
{
    auto bus = QDBusConnection::systemBus();
    auto call = QDBusMessage::createMethodCall("org.freedesktop.PolicyKit1",
        "/org/freedesktop/PolicyKit1/Authority", "org.freedesktop.PolicyKit1.Authority", "CheckAuthorization");
    QDBusArgument subject;
    subject.beginStructure();
    subject << QStringLiteral("system-bus-name") << QVariantMap{{"name", bus.baseService()}};
    subject.endStructure();
    QDBusArgument details;
    details.beginMap(QMetaType::fromType<QString>(), QMetaType::fromType<QString>());
    details.endMap();
    call << QVariant::fromValue(subject) << QString(firewall + action) << QVariant::fromValue(details)
         << quint32(interactive) << QString();
    call.setInteractiveAuthorizationAllowed(interactive);
    const auto reply = bus.call(call, QDBus::Block, interactive ? 120000 : 3000);
    if (reply.type() != QDBusMessage::ReplyMessage || reply.signature() != "(bba{ss})")
        return false;
    const auto result = reply.arguments().first().value<QDBusArgument>();
    bool allowed = false;
    result.beginStructure();
    result >> allowed;
    result.endStructure();
    return allowed;
}

QDBusMessage zoneCall(const QString &method, const QVariantList &args, bool interactive = false)
{
    auto call = QDBusMessage::createMethodCall(firewall, "/org/fedoraproject/FirewallD1",
                                                firewall + ".zone", method);
    call.setAutoStartService(false);
    call.setInteractiveAuthorizationAllowed(interactive);
    call.setArguments(args);
    return QDBusConnection::systemBus().call(call, QDBus::Block, interactive ? 120000 : 3000);
}

QVariant networkProperty(const QString &path, const QString &suffix, const QString &name)
{
    auto call = QDBusMessage::createMethodCall(manager, path, "org.freedesktop.DBus.Properties", "Get");
    call.setAutoStartService(false);
    call << QString(manager + suffix) << name;
    const QDBusReply<QDBusVariant> reply = QDBusConnection::systemBus().call(call, QDBus::Block, 3000);
    return reply.value().variant();
}
}

SharingFirewall::SharingFirewall(Feature feature) : feature(feature)
{
    const QSettings settings;
    const int saved = settings.value(timeoutKey).toInt();
    if (validTimeoutMinutes(saved)) {
        ruleMinutes = saved;
    } else {
        const int storageLimit = settings.value(QStringLiteral("StorageSharing/firewallTimeoutMinutes")).toInt();
        const int flingLimit = settings.value(QStringLiteral("Fling/firewallTimeoutMinutes")).toInt();
        ruleMinutes = qMin(validTimeoutMinutes(storageLimit) ? storageLimit : ruleMinutes,
                           validTimeoutMinutes(flingLimit) ? flingLimit : ruleMinutes);
    }
    timer.setInterval(5000);
    connect(&timer, &QTimer::timeout, this, [this] {
        if (!state.needsCheck)
            refresh();
    });
    connect(&watcher, &QFutureWatcher<State>::finished, this, [this] {
        const auto requestedConnection = state.connection;
        const auto requestedRule = state.rule;
        const auto requestedZone = state.zone;
        const bool requestedCheck = state.needsCheck;
        state = watcher.result();
        pending = authorizing = false;
        if (reset || (!clients && state.owned)) {
            refresh();
        } else if (clients && !timer.isActive()) {
            refresh();
        } else if (queued && canRequest() && state.needsCheck == requestedCheck
                   && state.connection == requestedConnection
                   && state.rule == requestedRule && state.zone == requestedZone) {
            refresh(true);
        }
        if (listener && listener->closed && !pending)
            deleteLater();
        queued = false;
        Q_EMIT changed();
    });
}

SharingFirewall::~SharingFirewall()
{
    // Never wait for an interactive authorization on shutdown. Firewalld
    // expires outstanding rules even if Index is killed.
    if (listener)
        listener->closed = true;
    if (storage)
        storage->closed = true;
    if (state.owned && !pending)
        (void)QtConcurrent::run(&SharingFirewall::check, feature, state, false, false, listener, false, storage);
}

QObject *SharingFirewall::internetAccess(int port, const QString &protocol, const QString &family, int seconds)
{
    // Index uses only the default Fling listener range. Never authorize an
    // arbitrary port from a pasted invitation or an unrelated service.
    if (feature != Feature::Fling || listener || port < 40824 || port > 40833 || seconds <= 0
        || (protocol != "tcp" && protocol != "udp") || (protocol == "udp" && family != "ipv4")
        || (family != "ipv4" && family != "ipv6" && family != "both"))
        return nullptr;

    auto *access = new SharingFirewall(Feature::Fling);
    access->setParent(this);
    access->listener = std::make_shared<Listener>();
    access->listener->port = QString::number(port);
    access->listener->protocol = protocol;
    access->listener->family = family;
    access->listener->deadline = now() + qMin(seconds, 300);
    return access;
}

void SharingFirewall::setTimeoutMinutes(int minutes)
{
    if (listener || (feature == Feature::Storage && clients) || !validTimeoutMinutes(minutes) || minutes == ruleMinutes)
        return;
    ruleMinutes = minutes;
    QSettings().setValue(timeoutKey, minutes);
    Q_EMIT changed();
    Q_EMIT timeoutMinutesChanged();
}

void SharingFirewall::watchStorage(const QString &connection, const QString &name, const QString &scope)
{
    storage = std::make_shared<StorageScope>();
    storage->connection = connection;
    storage->name = name;
    storage->subnet = scope;
    storage->duration = ruleMinutes * 60;
    requestStorageAccess = true;
    watch(true);
}

void SharingFirewall::watch(bool active)
{
    if (active) {
        if (++clients == 1)
            refresh();
    } else if (clients && --clients == 0) {
        if (listener)
            listener->closed = true;
        if (storage)
            storage->closed = true;
        requestStorageAccess = false;
        timer.stop();
        reset = true;
        refresh();
    }
}

bool SharingFirewall::canRequest() const
{
    return clients && !authorizing && !state.allowed && (state.needsCheck || state.deferredZone || !state.rule.isEmpty());
}

QString SharingFirewall::message() const
{
    if (!clients || state.allowed)
        return {};
    if (authorizing)
        return i18n("Waiting for authorization…");
    if (!state.error.isEmpty())
        return state.error;
    if (state.rule.isEmpty() && !state.deferredZone)
        return {};
    if (listener)
        return i18n("Allow incoming Internet transfers until pairing ends.");
    return feature != Feature::Storage
        ? i18n("Allow local transfers for up to %1 min.", ruleMinutes)
        : i18n("Allow local access while storage sharing is on.");
}

void SharingFirewall::allow()
{
    if (!canRequest())
        return;
    if (pending)
        queued = true;
    else
        refresh(true);
}

void SharingFirewall::refresh(bool request)
{
    if (pending)
        return;
    const bool active = clients && !reset;
    reset = false;
    // Consume the switch click once, even if a previous session was still closing.
    if (active && requestStorageAccess) {
        requestStorageAccess = false;
        request = true;
    }
    if (active && !timer.isActive())
        timer.start();
    pending = true;
    authorizing = request;
    state.lanDuration = ruleMinutes * 60;
    watcher.setFuture(QtConcurrent::run(&SharingFirewall::check, feature, state, active, request, listener, false, storage));
    if (request)
        Q_EMIT changed();
}

SharingFirewall::State SharingFirewall::check(Feature feature, State old, bool active, bool request,
                                              const std::shared_ptr<Listener> &listener, bool confirmed,
                                              const std::shared_ptr<StorageScope> &storage)
{
    const auto release = [&] {
        if (!old.owned || !authorized())
            return;
        if (old.ownedPortRules.isEmpty())
            zoneCall("removeRichRule", {old.zone, old.rule});
        for (const auto &rule : old.ownedPortRules)
            zoneCall("removeRichRule", {old.zone, rule});
    };
    if (!active || (feature == Feature::Storage && (!storage || storage->closed))
        || (listener && (listener->closed || now() >= listener->deadline))) {
        release();
        return {};
    }
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(firewall).value())
        return {};

    // Storage has its own explicit status retry. Fling never prompts for reads.
    const bool retry = request && old.needsCheck;
    const bool startingStorage = storage && request && !confirmed && !retry && old.rule.isEmpty();
    const bool interactiveRead = storage && (retry || startingStorage);
    const bool canReadZone = authorized(interactiveRead, QStringLiteral(".info"));
    const bool canReadRules = canReadZone && authorized(interactiveRead, QStringLiteral(".config.info"));
    if (storage && !canReadRules) {
        old.needsCheck = true;
        old.allowed = false;
        old.error = i18n("Could not check the sharing service. Check the firewall in Cinderward.");
        return old;
    }
    if (old.needsCheck) {
        request = false;
        old.needsCheck = false;
        old.error.clear();
    }

    State current;
    current.lanDuration = old.lanDuration;
    if (storage) {
        current.connection = storage->connection;
        current.interface = storage->name;
        current.scope = storage->subnet;
    } else {
        current.connection = networkProperty("/org/freedesktop/NetworkManager", "", "PrimaryConnection")
                                 .value<QDBusObjectPath>().path();
        if (!current.connection.isEmpty() && current.connection != "/") {
            const auto devices = qdbus_cast<QList<QDBusObjectPath>>(
                networkProperty(current.connection, ".Connection.Active", "Devices"));
            if (devices.size() == 1)
                current.interface = networkProperty(devices.first().path(), ".Device", "IpInterface").toString();
        }
        const auto nic = QNetworkInterface::interfaceFromName(current.interface);
        if (nic.isValid() && nic.flags().testFlag(QNetworkInterface::IsRunning)
            && !nic.flags().testFlag(QNetworkInterface::IsLoopBack)
            && !nic.flags().testFlag(QNetworkInterface::IsPointToPoint)) {
            if (listener) {
                current.scope = QStringLiteral("%1 %2").arg(listener->protocol.toUpper(), listener->port);
            } else {
                for (const auto &entry : nic.addressEntries()) {
                    const auto ip = entry.ip();
                    const int prefix = entry.prefixLength();
                    if (ip.protocol() != QAbstractSocket::IPv4Protocol || prefix < 8 || prefix > 30)
                        continue;
                    const auto network = QHostAddress(ip.toIPv4Address() & entry.netmask().toIPv4Address());
                    current.scope = network.toString() + "/" + QString::number(prefix);
                    break;
                }
            }
        }
    }
    const bool sameNetwork = current.connection == old.connection
        && current.interface == old.interface && current.scope == old.scope;
    if (!current.scope.isEmpty() && !canReadZone) {
        // Request only the change permission. Recheck the network and zone
        // after authorization, and never guess a zone if it is still unavailable.
        current.deferredZone = true;
        if (!sameNetwork)
            release();
        else if (old.owned && old.expiresAt > now())
            return old;
        if (request && sameNetwork && !confirmed) {
            if (authorized(true))
                return check(feature, current, true, true, listener, true, storage);
            current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
        } else if (confirmed) {
            current.error = i18n("Could not identify the local network. Check the firewall in Cinderward.");
        }
        return current;
    }
    if (!current.scope.isEmpty()) {
        const QDBusReply<QString> assigned = zoneCall("getZoneOfInterface", {current.interface});
        current.zone = assigned.value();
        if (assigned.isValid() && current.zone.isEmpty()) {
            auto call = QDBusMessage::createMethodCall(firewall, "/org/fedoraproject/FirewallD1",
                                                      firewall, "getDefaultZone");
            call.setAutoStartService(false);
            current.zone = QDBusReply<QString>(bus.call(call, QDBus::Block, 3000)).value();
        }
    }
    if (current.zone.isEmpty()) {
        release();
        current.error = i18n("Could not identify the local network. Check the firewall in Cinderward.");
        return current;
    }
    const QString service = feature == Feature::LocalSend ? QStringLiteral("mauikit-localsend")
        : feature == Feature::Fling ? QStringLiteral("mauikit-fling") : QStringLiteral("mauikit-storage");
    if (listener) {
        const QString family = listener->family == "both" ? QString()
            : QStringLiteral("family=\"%1\" ").arg(listener->family);
        current.rule = QStringLiteral("rule %1port port=\"%2\" protocol=\"%3\" accept")
                           .arg(family, listener->port, listener->protocol);
    } else {
        const auto family = current.scope.contains(':') ? QStringLiteral("ipv6") : QStringLiteral("ipv4");
        current.rule = QStringLiteral("rule family=\"%1\" source address=\"%2\" service name=\"%3\" accept")
                           .arg(family, current.scope, service);
    }
    const bool same = sameNetwork && current.zone == old.zone && current.rule == old.rule;
    if (!same)
        release();

    bool usePorts = feature == Feature::LocalSend && (!canReadRules || (same && !old.ownedPortRules.isEmpty()));
    bool matched = false;
    if (canReadRules && !usePorts) {
        const QDBusReply<bool> enabled = zoneCall("queryService", {current.zone, service});
        const QDBusReply<bool> openPort = listener
            ? QDBusReply<bool>(zoneCall("queryPort", {current.zone, listener->port, listener->protocol}))
            : enabled;
        const QDBusReply<bool> ruleMatch = zoneCall("queryRichRule", {current.zone, current.rule});
        if (!enabled.isValid() || !openPort.isValid() || !ruleMatch.isValid()) {
            if (feature != Feature::LocalSend) {
                if (same)
                    release();
                current.rule.clear();
                current.error = i18n("Could not check the sharing service. Check the firewall in Cinderward.");
                return current;
            }
            usePorts = true;
        }
        if ((enabled.isValid() && enabled.value()) || (openPort.isValid() && openPort.value())) {
            if (same)
                release();
            current.allowed = true;
            return current;
        }
        matched = ruleMatch.isValid() && ruleMatch.value();
    } else if (same && old.owned && old.expiresAt > now()) {
        // A successful temporary add is sufficient until its original deadline.
        return old;
    }
    // A newly installed service XML may not yet be loaded by firewalld.
    // Keep the same subnet and timeout without reloading the user's firewall.
    if (usePorts) {
        if (same && old.owned && old.expiresAt > now())
            return old;
        QStringList missing;
        for (const auto &protocol : {QStringLiteral("udp"), QStringLiteral("tcp")}) {
            const auto rule = QStringLiteral("rule family=\"ipv4\" source address=\"%1\" port port=\"53317\" protocol=\"%2\" accept")
                                  .arg(current.scope, protocol);
            if (canReadRules) {
                const QDBusReply<bool> present = zoneCall("queryRichRule", {current.zone, rule});
                if (present.isValid() && present.value())
                    continue;
            }
            missing.append(rule);
        }
        if (missing.isEmpty()) {
            current.allowed = true;
            return current;
        }
        if (!request || (!same && !(old.deferredZone && sameNetwork))) {
            if (same && !old.allowed)
                current.error = old.error;
            return current;
        }
        if (!confirmed && authorized(true))
            return check(feature, current, true, true, listener, true, storage);
        if (confirmed) {
            for (const auto &rule : missing) {
                const QDBusReply<QString> added = zoneCall("addRichRule", {current.zone, rule, current.lanDuration});
                if (!added.isValid()) {
                    for (const auto &owned : std::as_const(current.ownedPortRules))
                        zoneCall("removeRichRule", {current.zone, owned});
                    current.ownedPortRules.clear();
                    break;
                }
                current.ownedPortRules.append(rule);
            }
            if (!current.ownedPortRules.isEmpty()) {
                current.owned = current.allowed = true;
                current.expiresAt = now() + current.lanDuration;
                return current;
            }
        }
        current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
        return current;
    }
    const bool renew = same && old.owned && feature == Feature::Storage && now() >= old.renewAt;
    if (matched) {
        if (!same || !old.owned) {
            current.allowed = true;
            return current;
        }
        old.allowed = true;
        if (retry || !renew || !authorized())
            return old;
        if (zoneCall("removeRichRule", {old.zone, old.rule}).type() != QDBusMessage::ReplyMessage)
            return old;
    } else if (!request || (!same && !startingStorage && !(old.deferredZone && sameNetwork))) {
        if (same && !old.allowed)
            current.error = old.error;
        return current;
    }

    // Only an explicit click may open a Polkit prompt. A refused renewal
    // returns to the banner instead of prompting in the background.
    int duration = storage ? storage->duration : current.lanDuration;
    if (listener) {
        // The user may switch networks or close the dialog during Polkit authentication.
        if (!confirmed) {
            if (!authorized(true)) {
                current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
                return current;
            }
            return check(feature, current, true, true, listener, true, storage);
        }
        duration = int(listener->deadline - now());
        if (listener->closed || duration <= 0)
            return {};
    }
    if (storage && storage->closed)
        return {};
    if (storage && request && !confirmed) {
        if (!authorized(true)) {
            current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
            return current;
        }
        return check(feature, current, true, true, listener, true, storage);
    }
    // A cached grant may have expired since removing the previous rule.
    if (!request && !authorized())
        return current;
    const QDBusReply<QString> added = zoneCall("addRichRule", {current.zone, current.rule, duration}, request && !confirmed && !listener && !storage);
    if (added.isValid()) {
        current.allowed = current.owned = true;
        current.expiresAt = now() + duration;
        if (storage)
            current.renewAt = now() + duration - qMin(60, duration / 5);
        if (request)
            return check(feature, current, true, false, listener, false, storage);
    } else {
        current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
    }
    return current;
}
