#include "filepreviewer.h"

#include <QFutureWatcher>
#include <QFile>
#include <QStringDecoder>
#include <QtConcurrentRun>
#include <MauiKit4/FileBrowsing/fmstatic.h>

FilePreviewer::FilePreviewer(QObject *parent)
    : QObject(parent)
{
    m_settleTimer.setSingleShot(true);
    m_settleTimer.setInterval(150);
    connect(&m_settleTimer, &QTimer::timeout, this, &FilePreviewer::loadInfo);
}

FilePreviewer::~FilePreviewer()
{
    if (m_textCancelled)
        m_textCancelled->store(true);
}

void FilePreviewer::setUrl(const QUrl &url)
{
    if (m_url == url)
        return;
    m_url = url;
    ++m_revision;
    m_info.clear();
    Q_EMIT urlChanged();
    Q_EMIT infoChanged();
    m_settleTimer.start();
}

void FilePreviewer::loadInfo()
{
    if (m_settleTimer.isActive() || m_loading || !m_url.isValid() || m_url.isEmpty())
        return;
    m_loading = true;
    const auto revision = m_revision;
    const auto url = m_url;

    auto *watcher = new QFutureWatcher<QVariantMap>(this);
    connect(watcher, &QFutureWatcher<QVariantMap>::finished, this, [this, watcher, revision]() {
        m_loading = false;
        if (revision == m_revision)
        {
            m_info = watcher->result();
            Q_EMIT infoChanged();
        }
        watcher->deleteLater();
        if (revision != m_revision)
            loadInfo();
    });
    watcher->setFuture(QtConcurrent::run([url]() { return FMStatic::getFileInfo(url); }));
}

void FilePreviewer::loadTextPreview(const QUrl &url)
{
    if (m_textCancelled)
        m_textCancelled->store(true);
    m_textUrl = url;
    m_text.clear();
    m_truncated = false;
    Q_EMIT textChanged();
    m_textPending = true;
    startTextPreview();
}

void FilePreviewer::startTextPreview()
{
    if (m_textRunning || !m_textPending)
        return;
    m_textPending = false;
    m_textRunning = true;
    const auto url = m_textUrl;
    const auto cancelled = std::make_shared<std::atomic_bool>(false);
    m_textCancelled = cancelled;
    using Result = QPair<QString, bool>;
    auto *watcher = new QFutureWatcher<Result>(this);
    connect(watcher, &QFutureWatcher<Result>::finished, this, [this, watcher, cancelled]() {
        const auto result = watcher->result();
        watcher->deleteLater();
        m_textRunning = false;
        if (!cancelled->load())
        {
            m_text = result.first;
            m_truncated = result.second;
            Q_EMIT textChanged();
        }
        startTextPreview();
    });
    watcher->setFuture(QtConcurrent::run([url, cancelled]() -> Result {
        if (!url.isLocalFile() || cancelled->load())
            return {};
        QFile file(url.toLocalFile());
        if (!file.open(QIODevice::ReadOnly))
            return {};
        constexpr qint64 maximumBytes = 64 * 1024;
        QByteArray data = file.read(maximumBytes + 1);
        if (cancelled->load())
            return {};
        const bool truncated = data.size() > maximumBytes;
        data.truncate(maximumBytes);
        // A streaming decoder holds any partial final codepoint at the excerpt boundary.
        QStringDecoder decoder(QStringDecoder::Utf8);
        return {truncated ? QString(decoder(data)) : QString::fromUtf8(data), truncated};
    }));
}
