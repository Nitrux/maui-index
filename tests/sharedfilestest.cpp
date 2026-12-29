// SPDX-License-Identifier: GPL-3.0-or-later
#include "controllers/sharedfiles.h"
#include <MauiKit4/FileBrowsing/fileoperation.h>
#include <QtTest>
#include <QGuiApplication>

using namespace Qt::StringLiterals;
using MauiKit::Share::StorageSession;

class SharedFilesTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void transfer()
    {
        QTemporaryDir config, source, remote, destination;
        QVERIFY(config.isValid() && source.isValid() && remote.isValid() && destination.isValid());
        qputenv("XDG_CONFIG_HOME", QFile::encodeName(config.path()));
        QCoreApplication::setApplicationName(u"host"_s);
        StorageSession host;
        QCoreApplication::setApplicationName(u"client"_s);
        StorageSession client;
        const auto id = host.deviceId();
        const auto alias = u"Shared"_s;
        QVERIFY(host.authorize(client.deviceId(), u"Client"_s));
        QVERIFY(client.authorize(id, u"Host"_s));
        QVERIFY(host.shareFolder(client.deviceId(), alias, QUrl::fromLocalFile(remote.path()), true));
        QVERIFY(host.start(0, 0));
        QVERIFY(client.start(0, 0));
        QVERIFY(client.connectDevice(id, u"127.0.0.1"_s, host.port()));
        QTRY_VERIFY(client.devices().first().toMap().value(u"connected"_s).toBool());

        SharedFiles files(client);
        auto *operations = FileOperation::instance();
        QSignalSpy added(operations, &FileOperation::operationAdded);
        QSignalSpy complete(&files, &SharedFiles::completed);
        QSignalSpy failed(&files, &SharedFiles::failed);
        const auto name = u"example #1.txt"_s;
        QFile input(source.filePath(name));
        const QByteArray data(300000, 'a');
        QVERIFY(input.open(QIODevice::WriteOnly));
        QCOMPARE(input.write(data), data.size());
        input.close();
        QVERIFY(files.upload(id, alias, {}, QUrl::fromLocalFile(input.fileName())));
        QCOMPARE(added.size(), 1);
        QCOMPARE(operations->operationById(added.first().first().toInt()).value(u"totalBytes"_s).toLongLong(), data.size());
        QTRY_COMPARE(complete.size(), 1);
        FMList browser;
        browser.componentComplete();
        const QString root = u"shared:/"_s + id;
        browser.setPath(root);
        QTRY_COMPARE(browser.getCount(), 1);
        const auto grant = browser.items().first();
        QCOMPARE(grant.value(FMH::MODEL_KEY::IS_DIR), u"true"_s);
        QCOMPARE(grant.value(FMH::MODEL_KEY::LABEL), alias);
        browser.setPath(grant.value(FMH::MODEL_KEY::PATH));
        QCOMPARE(browser.getParentPath(), QUrl(root));
        QTRY_COMPARE(browser.getCount(), 1);
        const auto item = browser.items().first();
        QCOMPARE(item.value(FMH::MODEL_KEY::LABEL), name);
        const auto location = files.location(QUrl(item.value(FMH::MODEL_KEY::PATH)));
        QCOMPARE(location.value(u"peer"_s).toString(), id);
        QCOMPARE(location.value(u"folder"_s).toString(), alias);
        QCOMPARE(location.value(u"path"_s).toString(), name);
        QVERIFY(location.value(u"writable"_s).toBool());
        browser.navigateBack();
        QCOMPARE(browser.getPath(), root);
        QTRY_COMPARE(browser.getCount(), 1);
        QCOMPARE(browser.items().first().value(FMH::MODEL_KEY::LABEL), alias);

        const auto dest = QUrl::fromLocalFile(destination.path());
        QVERIFY(files.fetch(id, alias, name, data.size(), dest));
        QTRY_COMPARE(complete.size(), 2);
        QCOMPARE(files.localPath(complete.last().at(1).toUrl()), destination.filePath(name));
        QFile result(destination.filePath(name));
        QVERIFY(result.open(QIODevice::ReadOnly));
        QVERIFY(result.readAll() == data);
        QVERIFY(!files.fetch(id, alias, name, data.size(), dest));
        QVERIFY(files.fetch(id, alias, name, data.size(), {}));
        QTRY_COMPARE(complete.size(), 3);
        QVERIFY(complete.last().last().toBool());
        QVERIFY(QFileInfo::exists(complete.last().at(1).toUrl().toLocalFile()));
        QCOMPARE(failed.size(), 0);
        QVERIFY(files.fetch(id, alias, name, data.size() + 1, {}));
        QTRY_COMPARE(failed.size(), 1);
        QVERIFY(!files.busy());
        QCOMPARE(added.size(), 2); // Previews do not create file operations.

        QTemporaryDir batch;
        QVERIFY(batch.isValid());
        const auto secondName = u"second file.txt"_s;
        QFile second(remote.filePath(secondName));
        QVERIFY(second.open(QIODevice::WriteOnly));
        QCOMPARE(second.write("two"), 3);
        second.close();
        const QVariantList selection{
            QVariantMap{{u"path"_s, item.value(FMH::MODEL_KEY::PATH)}, {u"size"_s, QString::number(data.size())}},
            QVariantMap{{u"path"_s, QString(root + u"/Shared/second%20file.txt"_s)}, {u"size"_s, 3}}
        };
        const auto folder = QUrl::fromLocalFile(batch.path());
        QVERIFY(files.download(selection, folder));
        QCOMPARE(added.size(), 3);
        const int operation = added.last().first().toInt();
        const auto snapshot = operations->operationById(operation);
        QCOMPARE(snapshot.value(u"itemCount"_s).toInt(), 2);
        QCOMPARE(snapshot.value(u"totalBytes"_s).toLongLong(), data.size() + 3);
        operations->cancelOperation(operation);
        QTRY_VERIFY(!files.busy());
        QVERIFY(!QFileInfo::exists(batch.filePath(name)));
        QVERIFY(!QFileInfo::exists(batch.filePath(secondName)));
        QCOMPARE(complete.size(), 3);
        QCOMPARE(failed.size(), 1);

        QVERIFY(files.download(selection, folder));
        QTRY_COMPARE(complete.size(), 4);
        QCOMPARE(added.size(), 4);
        QCOMPARE(files.localPath(complete.last().at(1).toUrl()), batch.path());
        QFile firstCopy(batch.filePath(name)), secondCopy(batch.filePath(secondName));
        QVERIFY(firstCopy.open(QIODevice::ReadOnly));
        QVERIFY(secondCopy.open(QIODevice::ReadOnly));
        QCOMPARE(firstCopy.readAll(), data);
        QCOMPARE(secondCopy.readAll(), QByteArray("two"));
        QVERIFY(!files.download(selection, folder));
        QCOMPARE(operations->activeCount(), 0);
    }
};

int main(int argc, char **argv)
{
    QGuiApplication app(argc, argv);
    SharedFilesTest test;
    return QTest::qExec(&test, argc, argv);
}
#include "sharedfilestest.moc"
