// SPDX-License-Identifier: GPL-3.0-or-later
#include "sharedfiles.h"
#include <MauiKit4/FileBrowsing/fileoperation.h>
#include <QSet>
#include <limits>
#include <QDir>
#include <QDateTime>
#include <QMimeDatabase>
#include <QMimeType>
#include <KF6/KI18n/KLocalizedString>
#include <QFileInfo>
#include <QUuid>

using namespace Qt::StringLiterals;
using MauiKit::Share::StorageSession;

SharedFiles::SharedFiles(StorageSession &storage) : session(storage)
{
    FMList::setListingHandler(u"shared"_s, [this](const QUrl &url, FMList::ListingResult reply) {
        listings.enqueue({url, std::move(reply), {}});
        startListing();
    });
    connect(&session, &StorageSession::requestFinished, this, [this](int id, const QVariantMap &result) {
        if (id == listingRequest && listingRequest)
            listed(result);
        else if (!listingRequest)
            startListing();
    }, Qt::QueuedConnection);
    connect(this, &SharedFiles::busyChanged, this, &SharedFiles::startListing, Qt::QueuedConnection);
    connect(&session, &StorageSession::requestFinished, this, [this](int id, const QVariantMap &result) {
        if (!pending || id != pending)
            return;
        if (cancelled || result.contains(u"error"_s))
            return finish(false);
        if (output) {
            const auto data = result.value(u"data"_s);
            const auto eof = result.value(u"eof"_s);
            if (data.metaType().id() != QMetaType::QByteArray || eof.metaType().id() != QMetaType::Bool)
                return finish(false);
            const auto bytes = data.toByteArray();
            if (bytes.size() > expected - offset || (bytes.isEmpty() && !eof.toBool())
                || output->write(bytes) != bytes.size())
                return finish(false);
            offset += bytes.size();
            if (operation)
                FileOperation::instance()->updateTransfer(operation, transferred + offset, total);
            if (eof.toBool()) {
                if (offset != expected || !output->flush())
                    return finish(false);
                output->close();
                if (!output->rename(target))
                    return finish(false);
                output->setAutoRemove(false);
                if (!downloads.isEmpty()) {
                    transferred += expected;
                    output.reset();
                    if (!startDownload(downloads.dequeue(), downloadDirectory))
                        finish(false);
                    return;
                }
                return finish(true);
            }
        } else {
            if (!result.value(u"ok"_s).toBool())
                return finish(false);
            FileOperation::instance()->updateTransfer(operation, offset, total);
            if (offset == expected)
                return finish(true);
        }
        if (!next())
            finish(false);
    });
}

SharedFiles::~SharedFiles()
{
    FMList::setListingHandler(u"shared"_s, {});
}

QVariantMap SharedFiles::location(const QUrl &url) const
{
    if (url.scheme() != u"shared")
        return {};
    const auto path = url.path().section(u'/', 2);
    const auto id = url.path().section(u'/', 1, 1);
    const auto folder = path.section(u'/', 0, 0);
    return {{u"peer"_s, id}, {u"folder"_s, folder}, {u"path"_s, path.section(u'/', 1)},
            {u"writable"_s, writableFolders.value(id).contains(folder)}};
}

// StorageSession allows only one outstanding request per peer. Queue browser
// refreshes and Miller columns, including those opened during a file transfer.
void SharedFiles::startListing()
{
    if (listingRequest || listings.isEmpty() || busy())
        return;
    const auto &job = listings.head();
    const auto device = job.url.path().section(u'/', 1, 1);
    const auto path = job.url.path().section(u'/', 2);
    listingRequest = job.page < 0 ? session.list(device)
                                  : session.list(device, path.section(u'/', 0, 0), path.section(u'/', 1), job.page);
    if (!listingRequest)
        listed({});
}

void SharedFiles::listed(const QVariantMap &result)
{
    listingRequest = 0;
    auto &job = listings.head();
    const auto items = result.value(u"items"_s).toList();
    const bool ok = result.contains(u"items"_s) && !result.contains(u"error"_s);
    if (ok && job.page < 0) {
        QStringList writable;
        for (const auto &item : items) {
            const auto grant = item.toMap();
            if (grant.value(u"writable"_s).toBool())
                writable.append(grant.value(u"name"_s).toString());
        }
        writableFolders.insert(job.url.path().section(u'/', 1, 1), writable);
        if (job.url.path().count(u'/') > 1) {
            job.page = 0;
            startListing();
            return;
        }
    }
    if (ok) {
        using Key = FMH::MODEL_KEY;
        QMimeDatabase database;
        for (const auto &item : items) {
            const auto entry = item.toMap();
            const auto name = entry.value(u"name"_s).toString();
            if (name.isEmpty() || name == u"." || name == u".." || name.contains(u'/') || name.contains(QChar::Null))
                continue;
            QUrl child = job.url;
            child.setPath(job.url.path() + u'/' + name);
            const auto path = child.toString(QUrl::FullyEncoded);
            const bool dir = entry.value(u"directory"_s).toBool();
            const auto mime = dir ? database.mimeTypeForName(u"inode/directory"_s)
                                  : database.mimeTypeForFile(name, QMimeDatabase::MatchExtension);
            const auto modified = entry.contains(u"mtime"_s)
                ? QDateTime::fromSecsSinceEpoch(entry.value(u"mtime"_s).toLongLong()).toString(Qt::TextDate) : QString();
            job.rows.append(FMH::MODEL{{Key::LABEL, name}, {Key::NAME, name}, {Key::PATH, path}, {Key::URL, path},
                {Key::IS_DIR, QVariant(dir).toString()}, {Key::IS_FILE, QVariant(!dir).toString()},
                {Key::HIDDEN, QVariant(name.startsWith(u'.')).toString()}, {Key::MIME, mime.name()},
                {Key::ICON, dir ? u"folder"_s : mime.iconName()}, {Key::MODIFIED, modified},
                {Key::SIZE, entry.value(u"size"_s).toString()}});
        }
        if (job.page >= 0 && result.value(u"more"_s).toBool()) {
            ++job.page;
            startListing();
            return;
        }
    }
    const auto completed = listings.dequeue();
    completed.reply(completed.rows, ok ? QString() : i18n("The device is busy or disconnected."));
    QMetaObject::invokeMethod(this, &SharedFiles::startListing, Qt::QueuedConnection);
}

bool SharedFiles::download(const QVariantList &items, const QUrl &destination)
{
    if (busy() || items.isEmpty() || !destination.isLocalFile())
        return false;
    const QDir directory(destination.toLocalFile());
    if (!directory.isAbsolute() || !directory.exists())
        return false;

    QQueue<Download> queue;
    QSet<QString> names;
    qint64 bytes = 0;
    for (const auto &value : items) {
        const auto item = value.toMap();
        const auto source = location(item.value(u"path"_s).toUrl());
        const auto path = source.value(u"path"_s).toString();
        const auto name = path.section(u'/', -1);
        bool valid = false;
        const auto size = item.value(u"size"_s).toLongLong(&valid);
        const QFileInfo file(directory, name);
        if (!valid || size < 0 || size > std::numeric_limits<qint64>::max() - bytes
            || item.value(u"isdir"_s).toBool() || name.isEmpty() || name == u"." || name == u".."
            || name.contains(QChar::Null) || name.contains(u'\\') || names.contains(name)
            || file.exists() || file.isSymLink())
            return false;
        names.insert(name);
        bytes += size;
        queue.enqueue({source.value(u"peer"_s).toString(), source.value(u"folder"_s).toString(), path, size});
    }
    if (!startDownload(queue.dequeue(), destination))
        return false;
    downloads = std::move(queue);
    downloadDirectory = items.size() > 1 ? destination : QUrl{};
    track(items.size(), bytes);
    Q_EMIT busyChanged();
    return true;
}

bool SharedFiles::fetch(const QString &device, const QString &folder, const QString &path,
                        qint64 size, const QUrl &destination)
{
    if (busy() || !startDownload({device, folder, path, size}, destination))
        return false;
    if (!preview)
        track(1, size);
    Q_EMIT busyChanged();
    return true;
}

bool SharedFiles::startDownload(const Download &file, const QUrl &destination)
{
    const auto &[device, folder, path, size] = file;
    const auto name = path.section(u'/', -1);
    if (size < 0 || name.isEmpty() || name == u"." || name == u".."
        || name.contains(QChar::Null) || name.contains(u'\\'))
        return false;
    preview = destination.isEmpty();
    QString dir;
    if (preview) {
        if (!cache.isValid())
            return false;
        dir = cache.filePath(QUuid::createUuid().toString(QUuid::WithoutBraces));
        if (!QDir().mkdir(dir))
            return false;
    } else {
        dir = destination.toLocalFile();
        if (!QDir::isAbsolutePath(dir) || !QFileInfo(dir).isDir())
            return false;
    }
    target = QDir(dir).filePath(name);
    if (QFileInfo::exists(target) || QFileInfo(target).isSymLink())
        return false;
    output = std::make_unique<QTemporaryFile>(QDir(dir).filePath(u".index-XXXXXX"_s));
    if (!output->open()) {
        output.reset();
        return false;
    }
    peer = device;
    alias = folder;
    remote = path;
    expected = size;
    offset = 0;
    if (!next()) {
        output.reset();
        return false;
    }
    return true;
}

bool SharedFiles::upload(const QString &device, const QString &folder, const QString &directory,
                         const QUrl &source)
{
    if (busy() || !source.isLocalFile())
        return false;
    const QFileInfo info(source.toLocalFile());
    if (!info.isFile() || info.isSymLink())
        return false;
    input.setFileName(info.absoluteFilePath());
    if (!input.open(QIODevice::ReadOnly))
        return false;
    peer = device;
    alias = folder;
    remote = directory.isEmpty() ? info.fileName() : directory + u'/' + info.fileName();
    preview = false;
    target.clear();
    expected = input.size();
    offset = 0;
    if (!next()) {
        input.close();
        return false;
    }
    track(1, expected);
    Q_EMIT busyChanged();
    return true;
}

void SharedFiles::track(int count, qint64 bytes)
{
    total = bytes;
    transferred = 0;
    const auto source = count > 1 ? localPath(downloadDirectory) : remote.section(u'/', -1);
    operation = FileOperation::instance()->trackTransfer(this, output ? i18n("Download") : i18n("Upload File"),
                                                         source, count, total);
}

void SharedFiles::cancel()
{
    // Drain the outstanding storage request before allowing another operation.
    if (operation && (output || offset < expected))
        cancelled = true;
}

bool SharedFiles::next()
{
    if (output) {
        pending = session.read(peer, alias, remote, offset);
    } else {
        const auto count = qMin<qint64>(256 * 1024, expected - offset);
        const auto data = input.read(count);
        if (data.size() != count || input.error() != QFile::NoError)
            return false;
        pending = session.write(peer, alias, remote, data, offset, offset + count == expected);
        offset += count;
    }
    return pending != 0;
}

void SharedFiles::finish(bool success)
{
    const auto device = peer;
    const auto file = !downloadDirectory.isEmpty() ? downloadDirectory
                      : target.isEmpty() ? QUrl{} : QUrl::fromLocalFile(target);
    downloads.clear();
    downloadDirectory.clear();
    const bool stopped = cancelled;
    cancelled = false;
    if (operation) {
        const auto id = operation;
        operation = 0;
        FileOperation::instance()->finishTransfer(id, success, success || stopped ? QString()
            : i18n("The file transfer did not complete."));
    }
    const bool show = preview;
    pending = 0;
    output.reset();
    input.close();
    Q_EMIT busyChanged();
    if (success)
        Q_EMIT completed(device, file, show);
    else if (!stopped)
        Q_EMIT failed(device);
}
