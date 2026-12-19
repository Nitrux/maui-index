#include "controllers/filepreviewer.h"
#include "controllers/dirinfo.h"

#include <QFile>
#include <QGuiApplication>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>

class PreviewTest : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void textPreviewIsBounded()
    {
        QTemporaryDir directory;
        const auto path = directory.filePath(QStringLiteral("large.txt"));
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        QCOMPARE(file.write(QByteArray(128 * 1024, 'x')), qint64(128 * 1024));
        file.close();
        FilePreviewer preview;
        preview.loadTextPreview(QUrl::fromLocalFile(path));
        QTRY_VERIFY(preview.truncated());
        QCOMPARE(preview.text().size(), qsizetype(64 * 1024));
    }

    void excerptDoesNotSplitUtf8Characters()
    {
        QTemporaryDir directory;
        const auto path = directory.filePath(QStringLiteral("unicode.txt"));
        QFile file(path);
        QVERIFY(file.open(QIODevice::WriteOnly));
        const QByteArray prefix(64 * 1024 - 1, 'x');
        file.write(prefix + QByteArray::fromHex("e282ac") + "tail");
        file.close();
        FilePreviewer preview;
        preview.loadTextPreview(QUrl::fromLocalFile(path));
        QTRY_VERIFY(preview.truncated());
        QCOMPARE(preview.text(), QString::fromUtf8(prefix));
    }

    void supersededTextPreviewIsNeverPublished()
    {
        QTemporaryDir directory;
        const auto first = directory.filePath(QStringLiteral("first.txt"));
        const auto second = directory.filePath(QStringLiteral("second.txt"));
        for (const auto &path : {first, second})
        {
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(path == first ? QByteArray(128 * 1024, 'x') : QByteArray("latest"));
        }
        FilePreviewer preview;
        QStringList published;
        connect(&preview, &FilePreviewer::textChanged, this, [&]() {
            if (!preview.text().isEmpty())
                published.append(preview.text());
        });
        preview.loadTextPreview(QUrl::fromLocalFile(first));
        preview.loadTextPreview(QUrl::fromLocalFile(second));
        QTRY_COMPARE(preview.text(), QStringLiteral("latest"));
        QCOMPARE(published, QStringList{QStringLiteral("latest")});
        QVERIFY(!preview.truncated());
    }

    void supersededMetadataIsNeverPublished()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        const auto first = directory.filePath(QStringLiteral("first.txt"));
        const auto second = directory.filePath(QStringLiteral("second.txt"));
        for (const auto &path : {first, second})
        {
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write("text");
        }
        FilePreviewer preview;
        QStringList publishedPaths;
        connect(&preview, &FilePreviewer::infoChanged, this, [&]() {
            if (!preview.info().isEmpty())
                publishedPaths.append(preview.info().value(QStringLiteral("path")).toString());
        });
        preview.setUrl(QUrl::fromLocalFile(first));
        QTest::qWait(75);
        QVERIFY(preview.info().isEmpty());
        preview.setUrl(QUrl::fromLocalFile(second));
        QTest::qWait(75);
        QVERIFY(preview.info().isEmpty());
        QTRY_VERIFY(!preview.info().isEmpty());
        QCOMPARE(publishedPaths, QStringList{QUrl::fromLocalFile(second).toString()});
    }

    void clearingSelectionRejectsOutstandingMetadata()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        FilePreviewer preview;
        preview.setUrl(QUrl::fromLocalFile(directory.path()));
        preview.setUrl({});
        QSignalSpy changed(&preview, &FilePreviewer::infoChanged);
        QTest::qWait(100);
        QCOMPARE(changed.count(), 0);
        QVERIFY(preview.info().isEmpty());
    }

    void clearingFolderCancelsItsSizeJob()
    {
        QTemporaryDir directory;
        QVERIFY(directory.isValid());
        DirInfo info;
        info.setUrl(QUrl::fromLocalFile(directory.path()));
        info.setUrl({});
        QSignalSpy changed(&info, &DirInfo::sizeChanged);
        QTest::qWait(100);
        QCOMPARE(changed.count(), 0);
        QCOMPARE(info.size(), quint64(0));
        QCOMPARE(info.filesCount(), quint64(0));
    }
};

int main(int argc, char **argv)
{
    QGuiApplication application(argc, argv);
    QStandardPaths::setTestModeEnabled(true);
    PreviewTest test;
    return QTest::qExec(&test, argc, argv);
}

#include "previewtest.moc"
