// SPDX-License-Identifier: GPL-3.0-or-later
#include <index-safefolder.h>
#include <QStandardPaths>

#include <cstdio>
#include <QClipboard>
#include <QMimeData>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QUuid>
#include <QtTest>

static SafeFolderController::Configuration testConfiguration()
{
    auto config = safeFolderConfiguration();
    if (!qEnvironmentVariableIsSet("INDEX_REQUIRE_FUSE")) {
        config.executable = INDEX_SAFE_HELPER;
        config.profile.clear();
    }
    return config;
}

class SafeFolderTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void protectedPaths()
    {
        SafeFolderController folder(testConfiguration());
        const auto mount = folder.mountPath().toLocalFile();
        QVERIFY(folder.contains(folder.mountPath()));
        QVERIFY(folder.contains(QUrl::fromLocalFile(mount + "/private document")));
        QVERIFY(folder.contains(QUrl(mount + "/private document")));
        QVERIFY(!folder.contains(QUrl::fromLocalFile(mount + "-other/document")));
        QVERIFY(!folder.contains(QUrl::fromLocalFile(mount + "/../document")));
        QVERIFY(!folder.preferences().contains("warn"));
    }

    void existingStorage()
    {
        const auto config = safeFolderConfiguration();
        QCOMPARE(config.profile, QByteArray("nitrux-index-safefolder"));
        QVERIFY(config.executable.endsWith("/index/index-safefolder"));
        SafeFolderController folder(config);
        QCOMPARE(folder.mountPath().toLocalFile(), QDir(qEnvironmentVariable("XDG_RUNTIME_DIR")).filePath("Index/safe"));
        const QString path = QDir(qEnvironmentVariable("XDG_DATA_HOME")).filePath("Maui/index/safe");
        QVERIFY(QDir().mkpath(path));
        QTemporaryFile marker(path + "/fixture-XXXXXX");
        QVERIFY(marker.open());
        marker.close();
        QVERIFY(marker.rename(path + "/gocryptfs.conf"));
        QVERIFY(folder.initialized());
        QVERIFY(marker.remove());
        QVERIFY(!folder.initialized());
    }

    void encryptedRoundTrip()
    {
        SafeFolderController folder(testConfiguration());
        if (!folder.available() || !QFileInfo::exists("/dev/fuse")) {
            if (qEnvironmentVariableIsSet("INDEX_REQUIRE_FUSE"))
                QFAIL("Requires gocryptfs, fusermount3 and FUSE");
            QSKIP("Requires gocryptfs, fusermount3 and FUSE");
        }
        const auto tmp = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        QVERIFY(folder.mountPath().toLocalFile() == tmp + "/Index/safe");
        QVERIFY(!folder.initialized());
        QSignalSpy done(&folder, &SafeFolderController::finished);
        const auto password = QUuid::createUuid().toString();
        folder.authenticate(password, {});
        QVERIFY(done.wait(60000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(!folder.locked());
        {
            SafeFolderController second(testConfiguration());
            QCoreApplication::processEvents();
            QVERIFY(second.locked());
            QVERIFY(!second.busy());
            QVERIFY(second.canClose());
            QSignalSpy refused(&folder, &SafeFolderController::warning);
            folder.reset();
            QCOMPARE(refused.size(), 1);
            QVERIFY(!folder.busy() && folder.initialized());
        }
        QVERIFY(QFileInfo::exists(folder.mountPath().toLocalFile()));
        QProcess peer;
        peer.start(QCoreApplication::applicationFilePath(), {"--peer"});
        QVERIFY(peer.waitForReadyRead(10000));
        QCOMPARE(peer.readLine(), QByteArray("ready\n"));
        QVERIFY(folder.canClose());
        peer.closeWriteChannel();
        QVERIFY(peer.waitForFinished(10000));
        QCOMPARE(peer.exitCode(), 0);

        const auto source = tmp + "/test document";
        QFile file(source);
        QVERIFY(file.open(QIODevice::WriteOnly));
        file.write("private test content");
        file.close();
        folder.transfer({QUrl::fromLocalFile(source)}, {});
        QVERIFY(done.wait(15000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(!file.exists());
        const QString protectedPath = folder.mountPath().toLocalFile() + "/test document";
        auto *mime = new QMimeData;
        mime->setUrls({QUrl::fromLocalFile(protectedPath)});
        QGuiApplication::clipboard()->setMimeData(mime);
        const auto protectedUrl = QUrl::fromLocalFile(protectedPath);
        QVERIFY(!QFileInfo::exists(protectedPath));
        QCOMPARE(folder.request("list", folder.mountPath()).value("items").toList().size(), 1);
        QVERIFY(folder.request("stat", QUrl::fromLocalFile(tmp)).isEmpty());
        QVERIFY(folder.request("mkdir", folder.mountPath(), "../outside").isEmpty());
        QVERIFY(!folder.request("mkdir", folder.mountPath(), "nested").isEmpty());
        const auto nested = QUrl::fromLocalFile(folder.mountPath().toLocalFile() + "/nested");
        QVERIFY(!folder.request("create", nested, "first").isEmpty());
        QVERIFY(!folder.request("rename", QUrl(nested.toString() + "/first"), "second").isEmpty());
        QVERIFY(!folder.request("remove", nested).isEmpty());
        const auto previous = folder.preview(protectedUrl);
        QVERIFY(!previous.isEmpty());
        folder.releasePreview(previous);
        const auto handle = folder.preview(protectedUrl);
        QVERIFY(handle != previous);
        folder.releasePreview(previous);
        QFile reader(handle.toLocalFile());
        QVERIFY(reader.open(QIODevice::ReadOnly));
        QCOMPARE(reader.readAll(), QByteArray("private test content"));
        folder.releasePreview(handle);
        if (qEnvironmentVariableIsSet("INDEX_TEST_PRIVATE_BUS")) {
            auto message = QDBusMessage::createSignal("/org/nitrux/Desklock", "org.nitrux.Desklock", "LockedChanged");
            message << true;
            QVERIFY(QDBusConnection::sessionBus().send(message));
        } else {
            QVERIFY(QMetaObject::invokeMethod(&folder, "sessionLocked", Q_ARG(bool, true)));
        }
        QVERIFY(done.wait(15000));
        QVERIFY(!folder.locked() && folder.lockFailed() && folder.locking());
        QVERIFY(!QGuiApplication::clipboard()->mimeData() || !QGuiApplication::clipboard()->mimeData()->hasUrls());
        reader.close();
        QTRY_VERIFY_WITH_TIMEOUT(folder.locked(), 15000);
        QVERIFY(!folder.lockFailed());
        done.clear();
        const auto marker = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + "/safe.transfer";
        QFile interrupted(marker);
        QVERIFY(interrupted.open(QIODevice::WriteOnly));
        interrupted.close();
        QSignalSpy warnings(&folder, &SafeFolderController::warning);
        folder.authenticate("wrong passphrase", {});
        QVERIFY(done.wait(60000));
        QVERIFY(folder.locked());
        done.clear();
        folder.authenticate(password, {});
        QVERIFY(done.wait(60000));
        QVERIFY(!folder.locked());
        done.clear();
        QVERIFY(!interrupted.exists());
        QVERIFY(!warnings.isEmpty());
        folder.transfer({protectedUrl},
                        QUrl::fromLocalFile(tmp));
        QVERIFY(done.wait(15000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(!QFileInfo::exists(folder.mountPath().toLocalFile() + "/test document"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        QCOMPARE(file.readAll(), QByteArray("private test content"));
        const auto token = QUuid::createUuid().toString(QUuid::WithoutBraces);
        const QString recoveryName = "Recovery-" + token + ".jsonl";
        QFile log(tmp + "/." + recoveryName);
        QVERIFY(log.open(QIODevice::NewOnly | QIODevice::WriteOnly));
        const QJsonObject header{{"sources", QJsonArray{protectedPath}}, {"destination", tmp}};
        const QByteArray journalData = QJsonDocument(header).toJson(QJsonDocument::Compact) + "\n";
        QCOMPARE(log.write(journalData), journalData.size());
        log.close();
        folder.transfer({QUrl::fromLocalFile(log.fileName())}, {});
        QVERIFY(done.wait(15000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(interrupted.open(QIODevice::WriteOnly));
        interrupted.write(token.toLatin1());
        interrupted.close();
        QGuiApplication::clipboard()->setText("unrelated");
        QVERIFY(QMetaObject::invokeMethod(&folder, "sleeping", Q_ARG(bool, true)));
        QVERIFY(done.wait(15000));
        QVERIFY(folder.locked());
        QCOMPARE(QGuiApplication::clipboard()->text(), QStringLiteral("unrelated"));
        QVERIFY(QMetaObject::invokeMethod(&folder, "sleeping", Q_ARG(bool, false)));
        folder.authenticate(password, {});
        QVERIFY(done.wait(60000));
        const auto recoveryUrl = QUrl::fromLocalFile(folder.mountPath().toLocalFile() + "/" + recoveryName);
        const auto report = folder.preview(recoveryUrl);
        QFile recovered(report.toLocalFile());
        QVERIFY(recovered.open(QIODevice::ReadOnly));
        QCOMPARE(recovered.readAll(), journalData);
        recovered.close();
        folder.releasePreview(report);
        QVERIFY(!interrupted.exists());
        QVERIFY(file.exists());
        QVERIFY(!QFileInfo::exists(protectedPath));
        done.clear();
        // Acknowledgment must never bypass a verified active mount.
        QVERIFY(!folder.canClose(true));
        QVERIFY(done.wait(15000));
        QVERIFY(folder.locked());
        QVERIFY(folder.canClose());

        done.clear();
        folder.reset();
        QVERIFY(done.wait(15000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(folder.locked() && !folder.initialized());
        QVERIFY(file.exists());
        folder.authenticate(QUuid::createUuid().toString(), {});
        QVERIFY(done.wait(60000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(folder.initialized() && !folder.locked());
        QVERIFY(folder.request("stat", recoveryUrl).isEmpty());
        folder.reset();
        QVERIFY(done.wait(15000));
        QCOMPARE(done.takeFirst().at(1).toString(), QString());
        QVERIFY(folder.locked() && !folder.initialized());
    }
};

int main(int argc, char **argv)
{
    QCoreApplication::setApplicationName(QStringLiteral("index"));
    QCoreApplication::setOrganizationName(QStringLiteral("Maui"));
    if (argc == 2 && QByteArray(argv[1]) == "--peer") {
        QGuiApplication app(argc, argv);
        SafeFolderController folder(testConfiguration());
        QCoreApplication::processEvents();
        if (!folder.locked() || folder.busy() || !folder.canClose())
            return 1;
        puts("ready");
        fflush(stdout);
        getchar();
        return 0;
    }
    if (!qEnvironmentVariableIsSet("INDEX_TEST_PRIVATE_BUS"))
        qputenv("DBUS_SESSION_BUS_ADDRESS", "disabled:");
    qputenv("DBUS_SYSTEM_BUS_ADDRESS", "disabled:");
    QTemporaryDir sandbox(QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
                          + "/index-safe-test-XXXXXX");
    if (!sandbox.isValid())
        return 1;
    for (const auto key : {"XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME"}) {
        const auto path = sandbox.path() + "/" + key;
        if (!QDir().mkpath(path) || !QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner)
            || !qputenv(key, QFile::encodeName(path)))
            return 1;
    }
    QGuiApplication app(argc, argv);
    SafeFolderTest test;
    const int result = QTest::qExec(&test, argc, argv);
    QFile mounts("/proc/self/mountinfo");
    if (!mounts.open(QIODevice::ReadOnly) || mounts.readAll().contains(
            QFile::encodeName(sandbox.path() + "/XDG_RUNTIME_DIR/Index/safe "))) {
        sandbox.setAutoRemove(false);
        qWarning() << "Check the test mount before removing" << sandbox.path();
    }
    return result;
}

#include "safefoldertest.moc"
