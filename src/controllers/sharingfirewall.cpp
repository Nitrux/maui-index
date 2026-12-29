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

namespace {
const QString firewall = QStringLiteral("org.fedoraproject.FirewallD1");
const QString manager = QStringLiteral("org.freedesktop.NetworkManager");
const QString storageTimeoutKey = QStringLiteral("StorageSharing/firewallTimeoutMinutes");
constexpr int lifetime = 600;

bool validStorageMinutes(int minutes)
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
    if (feature == Feature::Storage) {
        const int saved = QSettings().value(storageTimeoutKey).toInt();
        if (validStorageMinutes(saved))
            storageMinutes = saved;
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
    if (feature != Feature::Storage || clients || !validStorageMinutes(minutes) || minutes == storageMinutes)
        return;
    storageMinutes = minutes;
    QSettings().setValue(storageTimeoutKey, minutes);
    Q_EMIT timeoutMinutesChanged();
}

void SharingFirewall::watchStorage(const QString &connection, const QString &name, const QString &scope)
{
    storage = std::make_shared<StorageScope>();
    storage->connection = connection;
    storage->name = name;
    storage->subnet = scope;
    storage->duration = storageMinutes * 60;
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
    return clients && !authorizing && !state.allowed && (state.needsCheck || !state.rule.isEmpty());
}

QString SharingFirewall::message() const
{
    if (!clients || state.allowed)
        return {};
    if (authorizing)
        return i18n("Waiting for authorization…");
    if (!state.error.isEmpty())
        return state.error;
    if (state.rule.isEmpty())
        return {};
    if (listener)
        return i18n("Allow Internet connections on %1 port %2 until pairing ends?", listener->protocol.toUpper(), listener->port);
    return feature == Feature::Fling
        ? i18n("Fling on %1 (%2) for up to 10 min.", state.interface, state.scope)
        : i18n("%1 (%2) while storage sharing is on.", state.interface, state.scope);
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
    watcher.setFuture(QtConcurrent::run(&SharingFirewall::check, feature, state, active, request, listener, false, storage));
    if (request)
        Q_EMIT changed();
}

SharingFirewall::State SharingFirewall::check(Feature feature, State old, bool active, bool request,
                                              const std::shared_ptr<Listener> &listener, bool confirmed,
                                              const std::shared_ptr<StorageScope> &storage)
{
    const auto release = [&] {
        if (old.owned && authorized())
            zoneCall("removeRichRule", {old.zone, old.rule});
    };
    if (!active || (feature == Feature::Storage && (!storage || storage->closed))
        || (listener && (listener->closed || now() >= listener->deadline))) {
        release();
        return {};
    }
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(firewall).value())
        return {};

    // A status retry may authorize reads, but never a firewall change.
    const bool retry = request && old.needsCheck;
    const bool startingStorage = storage && request && !confirmed && !retry && old.rule.isEmpty();
    const bool interactiveRead = retry || startingStorage;
    if (!authorized(interactiveRead, QStringLiteral(".info")) || !authorized(interactiveRead, QStringLiteral(".config.info"))) {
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
    const QString service = feature == Feature::Fling ? "mauikit-fling" : "mauikit-storage";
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
    const bool same = current.connection == old.connection && current.interface == old.interface
        && current.zone == old.zone && current.rule == old.rule;
    if (!same)
        release();

    const QDBusReply<bool> enabled = zoneCall("queryService", {current.zone, service});
    const QDBusReply<bool> openPort = listener
        ? QDBusReply<bool>(zoneCall("queryPort", {current.zone, listener->port, listener->protocol}))
        : enabled;
    const QDBusReply<bool> matched = zoneCall("queryRichRule", {current.zone, current.rule});
    if (!enabled.isValid() || !openPort.isValid() || !matched.isValid()) {
        if (same)
            release();
        current.rule.clear();
        current.error = i18n("Could not check the sharing service. Check the firewall in Cinderward.");
        return current;
    }
    if (enabled.value() || openPort.value()) {
        if (same)
            release();
        current.allowed = true;
        return current;
    }
    const bool renew = same && old.owned && feature == Feature::Storage && now() >= old.renewAt;
    if (matched.value()) {
        if (!same || !old.owned) {
            current.allowed = true;
            return current;
        }
        old.allowed = true;
        if (retry || !renew || !authorized())
            return old;
        if (zoneCall("removeRichRule", {old.zone, old.rule}).type() != QDBusMessage::ReplyMessage)
            return old;
    } else if ((!same && !startingStorage) || !request) {
        if (same && !old.allowed)
            current.error = old.error;
        return current;
    }

    // Only an explicit click may open a Polkit prompt. A refused renewal
    // returns to the banner instead of prompting in the background.
    int duration = storage ? storage->duration : lifetime;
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
    const QDBusReply<QString> added = zoneCall("addRichRule", {current.zone, current.rule, duration}, request && !listener && !storage);
    if (added.isValid()) {
        current.allowed = current.owned = true;
        if (storage)
            current.renewAt = now() + duration - qMin(60, duration / 5);
        if (request)
            return check(feature, current, true, false, listener, false, storage);
    } else {
        current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.scope);
    }
    return current;
}
