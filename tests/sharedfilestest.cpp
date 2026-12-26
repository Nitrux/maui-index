// SPDX-License-Identifier: GPL-3.0-or-later
#include "controllers/sharedfiles.h"
#include <QtTest>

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
        QSignalSpy complete(&files, &SharedFiles::completed);
        QSignalSpy failed(&files, &SharedFiles::failed);
        const auto name = u"example #1.txt"_s;
        QFile input(source.filePath(name));
        const QByteArray data(300000, 'a');
        QVERIFY(input.open(QIODevice::WriteOnly));
        QCOMPARE(input.write(data), data.size());
        input.close();
        QVERIFY(files.upload(id, alias, {}, QUrl::fromLocalFile(input.fileName())));
        QTRY_COMPARE(complete.size(), 1);
        const auto dest = QUrl::fromLocalFile(destination.path());
        QVERIFY(files.fetch(id, alias, name, data.size(), dest));
        QTRY_COMPARE(complete.size(), 2);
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
    }
};

QTEST_GUILESS_MAIN(SharedFilesTest)
#include "sharedfilestest.moc"
