// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <storagesession.h>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QTemporaryDir>
#include <QTemporaryFile>

class SharedFiles : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
public:
    explicit SharedFiles(MauiKit::Share::StorageSession &storage);
    bool busy() const { return pending != 0; }
    Q_INVOKABLE bool fetch(const QString &device, const QString &folder, const QString &path,
                           qint64 size, const QUrl &destination);
    Q_INVOKABLE bool upload(const QString &device, const QString &folder, const QString &directory,
                            const QUrl &source);
    Q_INVOKABLE QString folderName(const QUrl &url) const { return QFileInfo(QDir::cleanPath(url.toLocalFile())).fileName(); }
    Q_INVOKABLE QUrl folderUrl(const QString &path) const { return QUrl::fromLocalFile(path); }

Q_SIGNALS:
    void busyChanged();
    void completed(QString device, QUrl file, bool preview);
    void failed(QString device);

private:
    bool next();
    void finish(bool success);
    MauiKit::Share::StorageSession &session;
    QTemporaryDir cache;
    std::unique_ptr<QTemporaryFile> output;
    QFile input;
    QString peer, alias, remote, target;
    qint64 offset = 0, expected = 0;
    int pending = 0;
    bool preview = false;
};
