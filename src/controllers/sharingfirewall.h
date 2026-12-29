// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFutureWatcher>
#include <QTimer>
#include <atomic>
#include <memory>

class SharingFirewall final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(bool canRequest READ canRequest NOTIFY changed)
public:
    enum class Feature { Fling, Storage };
    explicit SharingFirewall(Feature feature);
    ~SharingFirewall() override;

    QString message() const;
    bool canRequest() const;
    void watchStorage(const QString &connection, const QString &name, const QString &scope);
    Q_INVOKABLE void watch(bool active);
    Q_INVOKABLE void allow();
    Q_INVOKABLE QObject *internetAccess(int port, const QString &protocol, const QString &family, int seconds);

Q_SIGNALS:
    void changed();

private:
    struct Listener {
        QString port, protocol, family;
        qint64 deadline = 0;
        std::atomic_bool closed{false};
    };
    std::shared_ptr<Listener> listener;
    struct State {
        QString connection, interface, zone, scope, rule;
        QString error;
        bool allowed = false;
        bool owned = false;
        qint64 renewAt = 0;
    };
    struct StorageScope {
        QString connection, name, subnet;
        std::atomic_bool closed{false};
    };
    std::shared_ptr<StorageScope> storage;
    void refresh(bool request = false);
    static State check(Feature feature, State previous, bool active, bool request,
                       const std::shared_ptr<Listener> &listener, bool confirmed,
                       const std::shared_ptr<StorageScope> &storage);
    Feature feature;
    State state;
    QTimer timer;
    QFutureWatcher<State> watcher;
    int clients = 0;
    bool pending = false;
    bool authorizing = false;
    bool reset = false;
    bool queued = false;
};
