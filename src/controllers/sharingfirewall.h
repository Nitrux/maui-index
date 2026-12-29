// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QFutureWatcher>
#include <QTimer>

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
    Q_INVOKABLE void watch(bool active);
    Q_INVOKABLE void allow();

Q_SIGNALS:
    void changed();

private:
    struct State {
        QString connection, interface, zone, subnet, rule;
        QString error;
        bool allowed = false;
        bool owned = false;
        qint64 renewAt = 0;
    };
    void refresh(bool request = false);
    static State check(Feature feature, State previous, bool active, bool request);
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
