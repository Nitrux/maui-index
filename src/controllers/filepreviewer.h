#pragma once

#include <QObject>
#include <QUrl>
#include <QVariantMap>
#include <QTimer>
#include <atomic>
#include <memory>

class FilePreviewer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QUrl url READ url WRITE setUrl NOTIFY urlChanged)
    Q_PROPERTY(QVariantMap info READ info NOTIFY infoChanged)
    Q_PROPERTY(QString text READ text NOTIFY textChanged)
    Q_PROPERTY(bool truncated READ truncated NOTIFY textChanged)
public:
    explicit FilePreviewer(QObject *parent = nullptr);
    QUrl url() const { return m_url; }
    QVariantMap info() const { return m_info; }
    void setUrl(const QUrl &url);
    ~FilePreviewer() override;
    QString text() const { return m_text; }
    bool truncated() const { return m_truncated; }
    Q_INVOKABLE void loadTextPreview(const QUrl &url);

Q_SIGNALS:
    void urlChanged();
    void infoChanged();
    void textChanged();

private:
    void loadInfo();
    void startTextPreview();
    QTimer m_settleTimer;
    QString m_text;
    bool m_truncated = false;
    bool m_textRunning = false;
    bool m_textPending = false;
    QUrl m_textUrl;
    std::shared_ptr<std::atomic_bool> m_textCancelled;
    bool m_loading = false;
    QUrl m_url;
    QVariantMap m_info;
    quint64 m_revision = 0;
};
