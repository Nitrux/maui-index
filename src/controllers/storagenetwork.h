// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <storagesession.h>
#include <QFutureWatcher>
#include <QDBusMessage>
#include <QTimer>

class SharingFirewall;

class StorageNetwork final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QStringList networks READ networks NOTIFY changed)
    Q_PROPERTY(int selected READ selected NOTIFY changed)
    Q_PROPERTY(bool starting READ isStarting NOTIFY changed)
    Q_PROPERTY(bool trusted READ trusted NOTIFY changed)
    Q_PROPERTY(bool includeVirtual READ includeVirtual WRITE setIncludeVirtual NOTIFY changed)
public:
    StorageNetwork(MauiKit::Share::StorageSession &session, SharingFirewall &firewall);
    QStringList networks() const;
    int selected() const;
    bool isStarting() const { return starting; }
    bool trusted() const;
    bool includeVirtual() const { return virtualAllowed; }
    void setIncludeVirtual(bool value);
    Q_INVOKABLE void selectNetwork(int index);
    Q_INVOKABLE void setTrusted(bool value);
    Q_INVOKABLE void start();
    Q_INVOKABLE void inspect(bool visible);

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void propertiesChanged(const QString &type, const QVariantMap &values, const QStringList &invalidated,
                           const QDBusMessage &message);
    void invalidate();

private:
    struct Network {
        QString label, device, connection, name, address, scope, key;
        int prefix;
        bool wifi, physical;
    };
    static QList<Network> scan(bool includeVirtual);
    void refresh();
    const Network *current() const;
    MauiKit::Share::StorageSession &session;
    SharingFirewall &firewall;
    QFutureWatcher<QList<Network>> watcher;
    QTimer timer;
    QList<Network> choices;
    QString selection;
    bool virtualAllowed = false, temporaryTrust = false, inspecting = false;
    bool pending = false, stale = false, starting = false;
};
