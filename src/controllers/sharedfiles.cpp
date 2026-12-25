// SPDX-License-Identifier: GPL-3.0-or-later
#include "sharedfiles.h"
#include <QDir>
#include <QFileInfo>
#include <QUuid>

using namespace Qt::StringLiterals;
using MauiKit::Share::StorageSession;

SharedFiles::SharedFiles(StorageSession &storage) : session(storage)
{
    connect(&session, &StorageSession::requestFinished, this, [this](int id, const QVariantMap &result) {
        if (!pending || id != pending)
            return;
        if (result.contains(u"error"_s))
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
            if (eof.toBool()) {
                if (offset != expected || !output->flush())
                    return finish(false);
                output->close();
                if (!output->rename(target))
                    return finish(false);
                output->setAutoRemove(false);
                return finish(true);
            }
        } else {
            if (!result.value(u"ok"_s).toBool())
                return finish(false);
            if (offset == expected)
                return finish(true);
        }
        if (!next())
            finish(false);
    });
}

bool SharedFiles::fetch(const QString &device, const QString &folder, const QString &path,
                        qint64 size, const QUrl &destination)
{
    const auto name = path.section(u'/', -1);
    if (busy() || size < 0 || name.isEmpty() || name == u"." || name == u".."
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
    Q_EMIT busyChanged();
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
    Q_EMIT busyChanged();
    return true;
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
    const auto file = target.isEmpty() ? QUrl{} : QUrl::fromLocalFile(target);
    const bool show = preview;
    pending = 0;
    output.reset();
    input.close();
    Q_EMIT busyChanged();
    if (success)
        Q_EMIT completed(device, file, show);
    else
        Q_EMIT failed(device);
}
