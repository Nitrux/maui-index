// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFutureWatcher>
#include <QTimer>
#include <QStringList>
#include <atomic>
#include <memory>

class SharingFirewall final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int timeoutMinutes READ timeoutMinutes WRITE setTimeoutMinutes NOTIFY timeoutMinutesChanged)
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(bool canRequest READ canRequest NOTIFY changed)
    Q_PROPERTY(bool needsCheck READ needsCheck NOTIFY changed)
public:
    enum class Feature { Fling, Storage, LocalSend };
    explicit SharingFirewall(Feature feature);
    ~SharingFirewall() override;

    int timeoutMinutes() const { return ruleMinutes; }
    void setTimeoutMinutes(int minutes);
    QString message() const;
    bool canRequest() const;
    bool needsCheck() const { return state.needsCheck; }
    void watchStorage(const QString &connection, const QString &name, const QString &scope);
    Q_INVOKABLE void watch(bool active);
    Q_INVOKABLE void allow();
    Q_INVOKABLE QObject *internetAccess(int port, const QString &protocol, const QString &family, int seconds);

Q_SIGNALS:
    void timeoutMinutesChanged();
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
        QStringList ownedPortRules;
        QString error;
        bool allowed = false;
        bool owned = false;
        bool needsCheck = false;
        bool deferredZone = false;
        qint64 expiresAt = 0;
        int lanDuration = 600;
        qint64 renewAt = 0;
    };
    struct StorageScope {
        QString connection, name, subnet;
        int duration = 0;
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
    int ruleMinutes = 10;
    int clients = 0;
    bool pending = false;
    bool authorizing = false;
    bool requestStorageAccess = false;
    bool reset = false;
    bool queued = false;
};
