// SPDX-License-Identifier: GPL-3.0-or-later
#include "sharingfirewall.h"

#include <KLocalizedString>
#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusReply>
#include <QNetworkInterface>
#include <QtConcurrentRun>
#include <chrono>

namespace {
const QString firewall = QStringLiteral("org.fedoraproject.FirewallD1");
const QString manager = QStringLiteral("org.freedesktop.NetworkManager");
constexpr int lifetime = 600;

qint64 now()
{
    using namespace std::chrono;
    return duration_cast<seconds>(steady_clock::now().time_since_epoch()).count();
}

// Firewalld can request interaction independently of the message flag.
// Never attempt unattended changes without an existing authorization.
bool authorized()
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
    call << QVariant::fromValue(subject) << QString(firewall + ".config") << QVariant::fromValue(details)
         << quint32(0) << QString();
    const auto reply = bus.call(call, QDBus::Block, 3000);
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
    timer.setInterval(5000);
    connect(&timer, &QTimer::timeout, this, [this] { refresh(); });
    connect(&watcher, &QFutureWatcher<State>::finished, this, [this] {
        const auto requestedConnection = state.connection;
        const auto requestedRule = state.rule;
        const auto requestedZone = state.zone;
        state = watcher.result();
        pending = authorizing = false;
        if (reset || (!clients && state.owned)) {
            refresh();
        } else if (clients && !timer.isActive()) {
            refresh();
        } else if (queued && canRequest() && state.connection == requestedConnection
                   && state.rule == requestedRule && state.zone == requestedZone) {
            refresh(true);
        }
        queued = false;
        Q_EMIT changed();
    });
}

SharingFirewall::~SharingFirewall()
{
    // Never wait for an interactive authorization on shutdown. Firewalld
    // expires outstanding rules even if Index is killed.
    if (state.owned && !pending)
        (void)QtConcurrent::run(&SharingFirewall::check, feature, state, false, false);
}

void SharingFirewall::watch(bool active)
{
    if (active) {
        if (++clients == 1)
            refresh();
    } else if (clients && --clients == 0) {
        timer.stop();
        reset = true;
        refresh();
    }
}

bool SharingFirewall::canRequest() const
{
    return clients && !authorizing && !state.allowed && !state.rule.isEmpty();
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
    return feature == Feature::Fling
        ? i18n("Fling on %1 (%2) for up to 10 min.", state.interface, state.subnet)
        : i18n("%1 (%2) while storage sharing is on.", state.interface, state.subnet);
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
    if (active && !timer.isActive())
        timer.start();
    pending = true;
    authorizing = request;
    watcher.setFuture(QtConcurrent::run(&SharingFirewall::check, feature, state, active, request));
    if (request)
        Q_EMIT changed();
}

SharingFirewall::State SharingFirewall::check(Feature feature, State old, bool active, bool request)
{
    const auto release = [&] {
        if (old.owned && authorized())
            zoneCall("removeRichRule", {old.zone, old.rule});
    };
    if (!active) {
        release();
        return {};
    }
    auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected() || !bus.interface() || !bus.interface()->isServiceRegistered(firewall).value())
        return {};

    State current;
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
        for (const auto &entry : nic.addressEntries()) {
            const auto ip = entry.ip();
            const int prefix = entry.prefixLength();
            if (ip.protocol() != QAbstractSocket::IPv4Protocol || prefix < 8 || prefix > 30)
                continue;
            const auto network = QHostAddress(ip.toIPv4Address() & entry.netmask().toIPv4Address());
            current.subnet = network.toString() + "/" + QString::number(prefix);
            break;
        }
    }
    if (!current.subnet.isEmpty()) {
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
    current.rule = QStringLiteral("rule family=\"ipv4\" source address=\"%1\" service name=\"%2\" accept")
                       .arg(current.subnet, service);
    const bool same = current.connection == old.connection && current.interface == old.interface
        && current.zone == old.zone && current.rule == old.rule;
    if (!same)
        release();

    const QDBusReply<bool> enabled = zoneCall("queryService", {current.zone, service});
    const QDBusReply<bool> matched = zoneCall("queryRichRule", {current.zone, current.rule});
    if (!enabled.isValid() || !matched.isValid()) {
        if (same)
            release();
        current.rule.clear();
        current.error = i18n("Could not check the sharing service. Check the firewall in Cinderward.");
        return current;
    }
    if (enabled.value()) {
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
        if (!renew || !authorized())
            return old;
        if (zoneCall("removeRichRule", {old.zone, old.rule}).type() != QDBusMessage::ReplyMessage)
            return old;
    } else if (!same || !request) {
        if (same && !old.allowed)
            current.error = old.error;
        return current;
    }

    // Only an explicit click may open a Polkit prompt. A refused renewal
    // returns to the banner instead of prompting in the background.
    const QDBusReply<QString> added = zoneCall("addRichRule", {current.zone, current.rule, lifetime}, request);
    if (added.isValid()) {
        current.allowed = current.owned = true;
        current.renewAt = now() + lifetime - 60;
        if (request)
            return check(feature, current, true, false);
    } else {
        current.error = i18n("Access was not granted for %1 (%2). Check the firewall or try again.", current.interface, current.subnet);
    }
    return current;
}
