// Copyright 2018-2023 Camilo Higuita <milo.h@aol.com>
// Copyright 2018-2023 Nitrux Latinoamericana S.C.
//
// SPDX-License-Identifier: GPL-3.0-or-later
#include <index-safefolder.h>
#include <MauiKit4/SafeStorage/moduleinfo.h>
#include <QCommandLineParser>
#include <QDate>
#include <QIcon>
#include <QApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QSurfaceFormat>
#include <QSysInfo>
#include <QScopeGuard>
#include <QUrl>

#include <MauiKit4/Core/mauiapp.h>
#include <MauiKit4/Accounts/moduleinfo.h>
#include <MauiKit4/Archiver/moduleinfo.h>
#include <MauiKit4/Documents/moduleinfo.h>
#include <MauiKit4/FileBrowsing/moduleinfo.h>
#include <MauiKit4/FileBrowsing/fmstatic.h>
#if __has_include(<MauiKit4/Share/moduleinfo.h>)
#include <MauiKit4/Share/moduleinfo.h>
#endif
#include <MauiKit4/Terminal/moduleinfo.h>
#include <MauiKit4/TextEditor/moduleinfo.h>

#include <KF6/KIO/kio_version.h>

#include <KAboutData>
#include <KLocalizedString>
#include <KLocalizedQmlContext>

#include "index_version.h"

#include "controllers/filepreviewer.h"
#include "controllers/dirinfo.h"
#include "controllers/folderconfig.h"
#include "controllers/fileproperties.h"
#include "controllers/patharrowbackground.h"
#include "controllers/networkpasswordmanager.h"
#include "controllers/sharedfiles.h"
#include "controllers/sharingfirewall.h"
#include "controllers/storagenetwork.h"

#include "index.h"

#include "models/recentfilesmodel.h"
#include "models/pathlist.h"
#include "models/storagemodel.h"

#define INDEX_URI "org.maui.index"

Q_DECL_EXPORT int main(int argc, char *argv[])
{
    QSurfaceFormat format;
    format.setAlphaBufferSize(8);
    QSurfaceFormat::setDefaultFormat(format);

    QApplication app(argc, argv);

    app.setOrganizationName(QStringLiteral("Maui"));
    app.setWindowIcon(QIcon("://assets/index.png"));

    KLocalizedString::setApplicationDomain("index-fm");

    KAboutData about(QStringLiteral("index"),
                     i18n("Index"),
                     INDEX_VERSION_STRING,
                     i18n("Browse, organize and preview your files."),
                     KAboutLicense::LGPL_V3,
                     i18n("© %1 Made by Nitrux | Built with MauiKit", QString::number(QDate::currentDate().year())),
                     QString(GIT_BRANCH) + "/" + QString(GIT_COMMIT_HASH));

    about.addAuthor(QStringLiteral("Camilo Higuita"), i18n("Developer"), QStringLiteral("milo.h@aol.com"));
    about.addAuthor(QStringLiteral("Uri Herrera"), i18n("Developer"), QStringLiteral("uri_herrera@nxos.org"));
    about.setHomepage("https://nxos.org");
    about.setProductName("nitrux/index");
    about.setOrganizationDomain(INDEX_URI);
    about.setDesktopFileName("org.maui.index");
    about.setProgramLogo(app.windowIcon());

    about.addComponent("KIO", "", KIO_VERSION_STRING);

    const auto addModule = [&about](const KAboutComponent &module, const QString &buildVersion) {
        about.addComponent(module.name(), buildVersion, module.version(), module.webAddress());
    };
    addModule(MauiKitAccounts::aboutData(), MauiKitAccounts::buildVersion());
    addModule(MauiKitArchiver::aboutData(), MauiKitArchiver::buildVersion());
    addModule(MauiKitDocuments::aboutData(), MauiKitDocuments::buildVersion());
    addModule(MauiKitFileBrowsing::aboutData(), MauiKitFileBrowsing::buildVersion());
#if __has_include(<MauiKit4/Share/moduleinfo.h>)
    addModule(MauiKitShare::aboutData(), MauiKitShare::buildVersion());
#endif
    addModule(MauiKitSafeStorage::aboutData(), MauiKitSafeStorage::buildVersion());
    addModule(MauiKitTerminal::aboutData(), MauiKitTerminal::buildVersion());
    addModule(MauiKitTextEditor::aboutData(), MauiKitTextEditor::buildVersion());

    KAboutData::setApplicationData(about);
    MauiApp::instance()->setIconName("qrc:/assets/index.svg");

    QCommandLineOption newWindowOption(QStringList() << "n" << "new", i18n("Open url in a new window."), "url");

    QCommandLineParser parser;

    parser.addOption(newWindowOption);

    about.setupCommandLine(&parser);

    parser.setApplicationDescription(about.shortDescription());
    parser.process(app);
    about.processCommandLine(&parser);

    const QStringList args = parser.positionalArguments();
    QStringList paths;
    
    if (!args.isEmpty())
    {
        for(const auto &path : args)
            paths << QUrl::fromUserInput(path).toString();
    }

    if(parser.isSet(newWindowOption))
    {
        paths = QStringList() << QUrl::fromUserInput(parser.value(newWindowOption)).toString() ;
    }
    if (IndexInstance::attachToExistingInstance(QUrl::fromStringList(paths), false, false, QString(), parser.isSet(newWindowOption)))
        return 0;

    IndexInstance::registerService();

    auto index = std::make_unique<Index>(nullptr);

    MauiKit::Share::StorageSession sharedStorage;
    SharedFiles sharedFiles(sharedStorage);
    SharingFirewall localSendFirewall(SharingFirewall::Feature::LocalSend);
    SharingFirewall flingFirewall(SharingFirewall::Feature::Fling);
    SharingFirewall storageFirewall(SharingFirewall::Feature::Storage);
    StorageNetwork storageNetwork(sharedStorage, storageFirewall);
    QObject::connect(&storageNetwork.nearby, &MauiKit::Share::NearbyDiscovery::visibilityChanged,
                     &flingFirewall, [&] {
        flingFirewall.watch(storageNetwork.nearby.visibility() != MauiKit::Share::NearbyDiscovery::Hidden);
    });
    SafeFolderController safeFolder(safeFolderConfiguration());
    FMStatic::setPrivateLocation(safeFolder.mountPath());
    FMStatic::setPrivateHandler([&safeFolder](const QString &op, const QUrl &url, const QVariant &argument) {
        return safeFolder.request(op, url, argument);
    });
    const auto unregisterFolder = qScopeGuard([] { FMStatic::setPrivateHandler({}); });
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("safeFolder", &safeFolder);
    engine.rootContext()->setContextObject(new KLocalizedQmlContext(&engine));

    engine.rootContext()->setContextProperty("inx", index.get());
    engine.rootContext()->setContextProperty("storageHostName", QSysInfo::machineHostName());
    engine.rootContext()->setContextProperty("sharedStorage", &sharedStorage);
    engine.rootContext()->setContextProperty("localSendFirewall", &localSendFirewall);
    engine.rootContext()->setContextProperty("flingFirewall", &flingFirewall);
    engine.rootContext()->setContextProperty("flingNearby", &storageNetwork.nearby);
    engine.rootContext()->setContextProperty("storageNetwork", &storageNetwork);
    engine.rootContext()->setContextProperty("storageFirewall", &storageFirewall);
    engine.rootContext()->setContextProperty("sharedFiles", &sharedFiles);
    qmlRegisterType<FilePreviewer>(INDEX_URI, 1, 0, "FilePreviewProvider");
    qmlRegisterType<RecentFilesModel>(INDEX_URI, 1, 0, "RecentFiles");
    qmlRegisterType<StorageModel>(INDEX_URI, 1, 0, "StorageModel");
    qmlRegisterType<DirInfo>(INDEX_URI, 1, 0, "DirInfo");
    qmlRegisterType<PathList>(INDEX_URI, 1, 0, "PathList");
    qmlRegisterType<FolderConfig>(INDEX_URI, 1, 0, "FolderConfig");
    qmlRegisterType<FileProperties>(INDEX_URI, 1, 0, "FileProperties");
    qmlRegisterType<Permission>(INDEX_URI, 1, 0, "Permission");
    qmlRegisterType<PathArrowBackground>(INDEX_URI, 1, 0, "PathArrowBackground");
    qmlRegisterSingletonInstance<NetworkPasswordManager>(INDEX_URI, 1, 0, "NetworkPasswordManager", &NetworkPasswordManager::instance());

    index->setEngine(&engine);
    if (!index->createWindow(paths))
        return -1;
    const int result = app.exec();
    index->setEngine(nullptr);
    return result;
}
