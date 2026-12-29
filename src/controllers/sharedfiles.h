// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <storagesession.h>
#include <MauiKit4/FileBrowsing/fmlist.h>
#include <QQueue>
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
    ~SharedFiles() override;
    Q_INVOKABLE QVariantMap location(const QUrl &url) const;
    bool busy() const { return pending != 0; }
    Q_INVOKABLE bool download(const QVariantList &items, const QUrl &destination);
    Q_INVOKABLE void cancel();
    Q_INVOKABLE QString localPath(const QUrl &file) const { return QDir::cleanPath(file.toLocalFile()); }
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
    struct Listing {
        QUrl url;
        FMList::ListingResult reply;
        FMH::MODEL_LIST rows;
        int page = -1;
    };
    QQueue<Listing> listings;
    int listingRequest = 0;
    QHash<QString, QStringList> writableFolders;
    void startListing();
    void listed(const QVariantMap &result);
    struct Download {
        QString device, folder, path;
        qint64 size;
    };
    QQueue<Download> downloads;
    QUrl downloadDirectory;
    int operation = 0;
    qint64 transferred = 0, total = 0;
    bool cancelled = false;
    bool startDownload(const Download &file, const QUrl &destination);
    void track(int count, qint64 bytes);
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
