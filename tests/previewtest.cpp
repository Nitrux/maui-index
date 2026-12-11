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
        preview.setUrl(QUrl::fromLocalFile(second));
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
