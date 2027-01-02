// SPDX-License-Identifier: GPL-3.0-or-later
#include <MauiKit4/FileBrowsing/fileoperation.h>
#include <QGuiApplication>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QtTest>
#include <memory>

using namespace Qt::StringLiterals;

class FlingTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void backgroundReceive_data()
    {
        QTest::addColumn<bool>("cancel");
        QTest::addColumn<bool>("missingFolder");
        QTest::newRow("complete") << false << false;
        QTest::newRow("cancel") << true << false;
        QTest::newRow("missing-folder") << false << true;
    }

    void backgroundReceive()
    {
        QFETCH(bool, cancel);
        QFETCH(bool, missingFolder);
        QTemporaryDir source, destination;
        QVERIFY(source.isValid() && destination.isValid());
        const QByteArray payload(512 * 1024, 'x');
        QFile file(source.filePath(u"payload"_s));
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(payload), payload.size());
        file.close();

        QTcpServer reservation;
        QVERIFY(reservation.listen(QHostAddress::LocalHost));
        const int port = reservation.serverPort();
        reservation.close();

        FileOperation operations;
        QSignalSpy added(&operations, &FileOperation::operationAdded);
        QQmlEngine engine;
        engine.rootContext()->setContextProperty(u"testOperations"_s, &operations);
        engine.rootContext()->setContextProperty(u"testPort"_s, port);
        engine.rootContext()->setContextProperty(u"testFile"_s, QUrl::fromLocalFile(file.fileName()));
        engine.rootContext()->setContextProperty(u"testFolder"_s, QUrl::fromLocalFile(
            missingFolder ? destination.filePath(u"missing"_s) : destination.path()));
        QQmlComponent component(&engine);
        component.setData(
            "import QtQuick\n"
            "import QtQuick.Controls\n"
            "import org.mauikit.share\n"
            "import org.mauikit.share.direct\n"
            "Window {\n"
            "    visible: true\n"
            "    ShareSheet { id: sheet; localOnly: true }\n"
            "    SendSession { id: sender; files: [testFile]; localOnly: true; lanPort: testPort; requireConfirmation: true }\n"
            "    readonly property string sending: sender.state\n"
            "    readonly property string receiving: sheet.direct.phase\n"
            "    readonly property bool detached: !sheet.direct.visible && !sheet.direct.session\n"
            "    function begin() {\n"
            "        sheet.direct.transferOperations = testOperations\n"
            "        sheet.direct.downloadLimit = 262144\n"
            "        sheet.direct.defaultDestination = testFolder\n"
            "        sender.start()\n"
            "    }\n"
            "    function receive() { sheet.direct.receiveNearby({deviceId: 'paired', name: 'Sender',\n"
            "        code: sender.code, endpoint: '127.0.0.1:' + testPort}) }\n"
            "    function confirm() { sender.confirmSend() }\n"
            "    readonly property bool canAccept: receiving === 'offered' && !!sheet.direct.standardButton(Dialog.Apply)?.enabled\n"
            "    function acceptOffer() { sheet.direct.standardButton(Dialog.Apply).click() }\n"
            "    function declineOffer() { sheet.direct.standardButton(Dialog.Cancel).click() }\n"
            "}", QUrl());
        QVERIFY2(component.isReady(), qPrintable(component.errorString()));
        std::unique_ptr<QObject> window(component.create());
        QVERIFY2(window, qPrintable(component.errorString()));
        QVERIFY(QMetaObject::invokeMethod(window.get(), "begin"));
        QTRY_COMPARE(window->property("sending").toString(), u"waiting"_s);
        QVERIFY(QMetaObject::invokeMethod(window.get(), "receive"));
        QTRY_COMPARE(window->property("sending").toString(), u"confirm_send"_s);
        QVERIFY(QMetaObject::invokeMethod(window.get(), "confirm"));
        QTRY_COMPARE(window->property("receiving").toString(), u"offered"_s);
        QCOMPARE(operations.activeCount(), 0);
        if (missingFolder) {
            QVERIFY(!window->property("canAccept").toBool());
            QVERIFY(QMetaObject::invokeMethod(window.get(), "declineOffer"));
            QTRY_COMPARE(window->property("sending").toString(), u"rejected"_s);
            QCOMPARE(added.count(), 0);
            QVERIFY(QDir(destination.path()).isEmpty(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot));
            return;
        }
        QTRY_VERIFY(window->property("canAccept").toBool());
        QVERIFY(QMetaObject::invokeMethod(window.get(), "acceptOffer"));
        QTRY_COMPARE(added.count(), 1);
        const int id = added.first().first().toInt();
        QTRY_VERIFY(window->property("detached").toBool());
        QCOMPARE(operations.operationById(id).value(u"totalBytes"_s).toLongLong(), payload.size());
        QTRY_VERIFY(operations.operationById(id).value(u"speed"_s).toLongLong() > 0);
        if (cancel)
            operations.cancelOperation(id);
        QTRY_COMPARE_WITH_TIMEOUT(window->property("sending").toString(), cancel ? u"cancelled"_s : u"finished"_s, 10000);
        QTRY_COMPARE(operations.operationCount(), 0);
        if (cancel) {
            QVERIFY(QDir(destination.path()).isEmpty(QDir::AllEntries | QDir::Hidden | QDir::NoDotAndDotDot));
        } else {
            QFile received(destination.filePath(u"payload"_s));
            QVERIFY(received.open(QIODevice::ReadOnly));
            QCOMPARE(received.readAll(), payload);
        }
    }
};

QTEST_MAIN(FlingTest)
#include "flingtest.moc"
