// SPDX-License-Identifier: GPL-3.0-or-later
#include "storagenetwork.h"
#include "sharingfirewall.h"

#include <QCryptographicHash>
#include <QDBusConnection>
#include <QHostAddress>
#include <QDBusReply>
#include <QDBusServiceWatcher>
#include <QNetworkInterface>
#include <QtConcurrentRun>

namespace {
const QString manager = QStringLiteral("org.freedesktop.NetworkManager");
const QString root = QStringLiteral("/org/freedesktop/NetworkManager");

QVariantMap properties(const QString &path, const QString &suffix)
{
    auto call = QDBusMessage::createMethodCall(manager, path, "org.freedesktop.DBus.Properties", "GetAll");
    call.setAutoStartService(false);
    call << QString(manager + suffix);
    const QDBusReply<QVariantMap> reply = QDBusConnection::systemBus().call(call, QDBus::Block, 1500);
    return reply.value();
}
}

QList<StorageNetwork::Network> StorageNetwork::scan(bool includeVirtual)
{
    QList<Network> result;
    auto call = QDBusMessage::createMethodCall(manager, root, manager, "GetDevices");
    call.setAutoStartService(false);
    const QDBusReply<QList<QDBusObjectPath>> reply = QDBusConnection::systemBus().call(call, QDBus::Block, 1500);
    const auto devices = reply.value();
    for (const auto &device : devices) {
        const auto info = properties(device.path(), ".Device");
        if (info.value("State").toUInt() != 100) // NM_DEVICE_STATE_ACTIVATED
            continue;
        const QString name = info.value("IpInterface").toString();
        const auto nic = QNetworkInterface::interfaceFromName(name);
        if (!nic.isValid() || !nic.flags().testFlag(QNetworkInterface::IsRunning)
            || nic.flags().testFlag(QNetworkInterface::IsLoopBack))
            continue;
        const auto type = info.value("DeviceType").toUInt();
        const bool physical = ((type == 1 && nic.type() == QNetworkInterface::Ethernet)
                               || (type == 2 && nic.type() == QNetworkInterface::Wifi))
            && info.contains("Capabilities")
            && !(info.value("Capabilities").toUInt() & 4) // NM_DEVICE_CAP_IS_SOFTWARE
            && !nic.flags().testFlag(QNetworkInterface::IsPointToPoint);
        if (!physical && !includeVirtual)
            continue;
        const auto path = info.value("ActiveConnection").value<QDBusObjectPath>().path();
        if (path.isEmpty() || path == "/")
            continue;
        const auto active = properties(path, ".Connection.Active");
        const auto uuid = active.value("Uuid").toString();
        if (active.value("State").toUInt() != 2 || uuid.isEmpty())
            continue;
        for (const auto &entry : nic.addressEntries()) {
            auto ip = entry.ip();
            const bool ipv6 = ip.protocol() == QAbstractSocket::IPv6Protocol;
            const int prefix = entry.prefixLength();
            if (ip.isLoopback() || ip.isNull() || prefix < (ipv6 ? 64 : 8) || prefix > (ipv6 ? 128 : 32))
                continue;
            const auto address = ip.toString();
            ip.setScopeId({});
            const auto subnet = QHostAddress::parseSubnet(ip.toString() + "/" + QString::number(prefix));
            if (subnet.second != prefix)
                continue;
            const auto scope = subnet.first.toString() + "/" + QString::number(prefix);
            const auto key = QCryptographicHash::hash((uuid + "|" + name + "|" + scope).toUtf8(),
                                                      QCryptographicHash::Sha256).toHex();
            const auto label = QStringLiteral("%1 (%2) · %3").arg(active.value("Id").toString(), name, address);
            result.append(Network{label, device.path(), path, name, address, scope, QString::fromLatin1(key),
                                  prefix, physical && type == 2, physical});
        }
    }
    return result;
}

StorageNetwork::StorageNetwork(MauiKit::Share::StorageSession &storage, SharingFirewall &access)
    : session(storage), firewall(access)
{
    auto bus = QDBusConnection::systemBus();
    bus.connect(manager, QString(), "org.freedesktop.DBus.Properties", "PropertiesChanged", this,
                SLOT(propertiesChanged(QString,QVariantMap,QStringList,QDBusMessage)));
    auto *service = new QDBusServiceWatcher(manager, bus, QDBusServiceWatcher::WatchForOwnerChange, this);
    connect(service, &QDBusServiceWatcher::serviceOwnerChanged, this, &StorageNetwork::invalidate);
    connect(&nearby, &MauiKit::Share::NearbyDiscovery::visibilityChanged, this, [this] {
        if (nearby.visibility() != MauiKit::Share::NearbyDiscovery::Hidden)
            timer.start();
        else if (!inspecting && !session.enabled())
            timer.stop();
    });
    timer.setInterval(3000);
    connect(&timer, &QTimer::timeout, this, &StorageNetwork::refresh);
    connect(&session, &MauiKit::Share::StorageSession::enabledChanged, this, [this] {
        if (!session.enabled()) {
            firewall.watch(false);
            if (!inspecting && nearby.visibility() == MauiKit::Share::NearbyDiscovery::Hidden)
                timer.stop();
        }
    });
    connect(&watcher, &QFutureWatcher<QList<Network>>::finished, this, [this] {
        pending = false;
        if (stale) {
            stale = false;
            refresh();
            return;
        }
        const auto previous = current() ? *current() : Network{};
        const auto oldLabels = networks();
        choices = watcher.result();
        const auto *item = current();
        const bool replaced = !item || item->connection != previous.connection || item->device != previous.device
            || item->key != previous.key || item->wifi != previous.wifi;
        if (replaced) {
            nearby.stop();
            session.stop();
            starting = false;
            selection = choices.isEmpty() ? QString() : choices.first().label;
        }
        if (replaced || oldLabels != networks())
            Q_EMIT changed();
        if (starting) {
            starting = false;
            item = current();
            if (item) {
                const auto selectedNetwork = *item;
                if (session.startOnNetwork(selectedNetwork.name, selectedNetwork.address, selectedNetwork.prefix))
                    firewall.watchStorage(selectedNetwork.connection, selectedNetwork.name, selectedNetwork.scope);
            }
            Q_EMIT changed();
        }
    });
}

void StorageNetwork::propertiesChanged(const QString &, const QVariantMap &values, const QStringList &invalidated,
                                       const QDBusMessage &message)
{
    const auto *item = current();
    if (!item)
        return;
    const auto path = message.path();
    if (path != item->device && path != item->connection)
        return;
    for (const auto &key : {"ActiveConnection", "State", "IpInterface", "Ip4Config", "Ip6Config", "Uuid", "Carrier"}) {
        if (values.contains(key) || invalidated.contains(key)) {
            invalidate();
            return;
        }
    }
}

void StorageNetwork::invalidate()
{
    nearby.stop();
    session.stop();
    selection.clear();
    starting = false;
    stale = pending;
    Q_EMIT changed();
}

void StorageNetwork::refresh()
{
    if (pending || (!inspecting && !session.enabled() && !starting && nearby.visibility() == MauiKit::Share::NearbyDiscovery::Hidden))
        return;
    pending = true;
    watcher.setFuture(QtConcurrent::run(&StorageNetwork::scan, virtualAllowed));
}

void StorageNetwork::inspect(bool visible)
{
    inspecting = visible;
    if (!visible && starting) {
        starting = false;
        Q_EMIT changed();
    }
    if (visible || session.enabled() || nearby.visibility() != MauiKit::Share::NearbyDiscovery::Hidden) {
        timer.start();
        refresh();
    } else {
        timer.stop();
    }
}

QStringList StorageNetwork::networks() const
{
    QStringList labels;
    for (const auto &item : choices)
        labels.append(item.label);
    return labels;
}

int StorageNetwork::selected() const
{
    return networks().indexOf(selection);
}

const StorageNetwork::Network *StorageNetwork::current() const
{
    const int index = selected();
    return index < 0 ? nullptr : &choices.at(index);
}

void StorageNetwork::setIncludeVirtual(bool value)
{
    if (virtualAllowed == value || session.enabled() || starting)
        return;
    virtualAllowed = value;
    if (!value && current() && !current()->physical) {
        choices.clear();
        invalidate();
    } else {
        if (!value) {
            for (int i = choices.size() - 1; i >= 0; --i)
                if (!choices.at(i).physical)
                    choices.removeAt(i);
        }
        stale = pending;
        Q_EMIT changed();
    }
    refresh();
}

void StorageNetwork::selectNetwork(int index)
{
    if (session.enabled() || starting || index == selected() || index < 0 || index >= choices.size())
        return;
    nearby.stop();
    selection = choices.at(index).label;
    Q_EMIT changed();
}

bool StorageNetwork::setVisibility(int mode)
{
    using Discovery = MauiKit::Share::NearbyDiscovery;
    if (mode == Discovery::Hidden) {
        nearby.stop();
        return true;
    }
    const auto *item = current();
    if (!item || (mode != Discovery::MyDevices && mode != Discovery::EveryoneNearby))
        return false;
    return nearby.start(session.deviceIdentity(), item->name, item->address, item->prefix,
                        static_cast<Discovery::Visibility>(mode));
}

void StorageNetwork::start()
{
    if (!inspecting || !current() || session.enabled() || starting)
        return;
    starting = true;
    Q_EMIT changed();
    stale = pending;
    refresh();
}
