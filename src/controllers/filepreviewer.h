#pragma once

#include <QObject>
#include <QUrl>
#include <QVariantMap>

class FilePreviewer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl url READ url WRITE setUrl NOTIFY urlChanged)
    Q_PROPERTY(QVariantMap info READ info NOTIFY infoChanged)
public:
    explicit FilePreviewer(QObject *parent = nullptr);
    QUrl url() const { return m_url; }
    QVariantMap info() const { return m_info; }
    void setUrl(const QUrl &url);

Q_SIGNALS:
    void urlChanged();
    void infoChanged();

private:
    void loadInfo();
    bool m_loading = false;
    QUrl m_url;
    QVariantMap m_info;
    quint64 m_revision = 0;
};
