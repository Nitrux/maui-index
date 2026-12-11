#include "filepreviewer.h"

#include <QFutureWatcher>
#include <QtConcurrentRun>
#include <MauiKit4/FileBrowsing/fmstatic.h>

FilePreviewer::FilePreviewer(QObject *parent)
    : QObject(parent)
{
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
    loadInfo();
}

void FilePreviewer::loadInfo()
{
    if (m_loading || !m_url.isValid() || m_url.isEmpty())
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
