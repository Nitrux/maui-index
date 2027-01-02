// Copyright 2018-2020 Camilo Higuita <milo.h@aol.com>
// Copyright 2018-2020 Nitrux Latinoamericana S.C.
//
// SPDX-License-Identifier: GPL-3.0-or-later

#include "index.h"

#include <QGuiApplication>
#include <QQuickWindow>
#include <QQmlApplicationEngine>

#include <QFileInfo>
#include <QDir>

#include <QProcess>
#include <QStandardPaths>
#include <QSet>

#include <algorithm>

#include <KF6/KI18n/KLazyLocalizedString>

#include <MauiKit4/Core/fmh.h>
#include <MauiKit4/FileBrowsing/fmstatic.h>

#include "indexinterface.h"
#include "indexadaptor.h"


QVector<QPair<QSharedPointer<OrgKdeIndexActionsInterface>, QStringList>> IndexInstance::appInstances(const QString& preferredService)
{
    QVector<QPair<QSharedPointer<OrgKdeIndexActionsInterface>, QStringList>> dolphinInterfaces;

    if (!preferredService.isEmpty())
    {
        QSharedPointer<OrgKdeIndexActionsInterface> preferredInterface(
            new OrgKdeIndexActionsInterface(preferredService,
                                            QStringLiteral("/Actions"),
                                            QDBusConnection::sessionBus()));

        if (preferredInterface->isValid() && !preferredInterface->lastError().isValid()) {
            dolphinInterfaces.append(qMakePair(preferredInterface, QStringList()));
        }
    }

           // Look for dolphin instances among all available dbus services.
    QDBusConnectionInterface *sessionInterface = QDBusConnection::sessionBus().interface();
    const QStringList dbusServices = sessionInterface ? sessionInterface->registeredServiceNames().value() : QStringList();
    // Don't match the service without trailing "-" (unique instance)
    const QString pattern = QStringLiteral("org.kde.index-");

           // Don't match the pid without leading "-"
    const QString myPid = QLatin1Char('-') + QString::number(QCoreApplication::applicationPid());

    for (const QString& service : dbusServices)
    {
        if (service.startsWith(pattern) && !service.endsWith(myPid))
        {
                   // Check if instance can handle our URLs
            QSharedPointer<OrgKdeIndexActionsInterface> interface(
                new OrgKdeIndexActionsInterface(service,
                                                QStringLiteral("/Actions"),
                                                QDBusConnection::sessionBus()));
            if (interface->isValid() && !interface->lastError().isValid())
            {
                dolphinInterfaces.append(qMakePair(interface, QStringList()));
            }
        }
    }

    return dolphinInterfaces;
}

bool IndexInstance::attachToExistingInstance(const QList<QUrl>& inputUrls, bool openFiles, bool splitView, const QString& preferredService, bool newWindow)
{
    bool attached = false;

    auto dolphinInterfaces = appInstances(preferredService);
    if (dolphinInterfaces.isEmpty())
    {
        return false;
    }

    if (newWindow || inputUrls.isEmpty())
    {
        for (const auto &interface : std::as_const(dolphinInterfaces))
        {
            auto reply = interface.first->openWindow(inputUrls.isEmpty() ? QString() : inputUrls.first().toString());
            reply.waitForFinished();
            if (!reply.isError())
                return true;
        }
        return false;
    }

    QStringList newUrls;

           // check to see if any instances already have any of the given URLs open
    const auto urls = QUrl::toStringList(inputUrls);
    for (const QString& url : urls)
    {
        bool urlFound = false;

        for (auto& interface: dolphinInterfaces)
        {
            auto isUrlOpenReply = interface.first->isUrlOpen(url);
            isUrlOpenReply.waitForFinished();

            if (!isUrlOpenReply.isError() && isUrlOpenReply.value())
            {
                interface.second.append(url);
                urlFound = true;
                break;
            }
        }

        if (!urlFound)
        {
            newUrls.append(url);
        }
    }

    for (const auto& interface: std::as_const(dolphinInterfaces))
    {
        auto reply = openFiles ? interface.first->openFiles(newUrls, splitView) : interface.first->openDirectories(newUrls, splitView);
        reply.waitForFinished();

        if (!reply.isError())
        {
            interface.first->activateWindow();
            attached = true;
            break;
        }
    }

    return attached;
}


bool IndexInstance::registerService()
{
    QDBusConnectionInterface *iface = QDBusConnection::sessionBus().interface();

    auto registration = iface->registerService(QStringLiteral("org.kde.index-%1").arg(QCoreApplication::applicationPid()),
                                               QDBusConnectionInterface::ReplaceExistingService,
                                               QDBusConnectionInterface::DontAllowReplacement);

    if (!registration.isValid())
    {
        qWarning("2 Failed to register D-Bus service \"%s\" on session bus: \"%s\"",
                 qPrintable("org.kde.index"),
                 qPrintable(registration.error().message()));
        return false;
    }

    return true;
}

Index::Index(QObject *parent)
    : QObject(parent)
{
    refreshTerminalShaders();
    new ActionsAdaptor(this);
    if(!QDBusConnection::sessionBus().registerObject(QStringLiteral("/Actions"), this))
    {
        return;
    }
}

void Index::refreshTerminalShaders()
{
    QVariantList shaders;
    shaders.append(QVariantMap{{QStringLiteral("name"), i18n("None")},
                               {QStringLiteral("fileName"), QString()},
                               {QStringLiteral("url"), QUrl()}});
    QSet<QString> names;
    const auto locations = QStandardPaths::standardLocations(QStandardPaths::GenericDataLocation);
    for (const QString &location : locations)
    {
        const QDir directory(location + QStringLiteral("/shaders/mauikit-terminal"));
        const auto files = directory.entryInfoList({QStringLiteral("*.glsl")}, QDir::Files | QDir::Readable,
                                                   QDir::Name | QDir::IgnoreCase);
        for (const QFileInfo &file : files)
        {
            // XDG lists the user's data directory first. Its files override
            // system shaders with the same filename.
            if (names.contains(file.fileName()))
                continue;
            names.insert(file.fileName());
            shaders.append(QVariantMap{{QStringLiteral("name"), file.fileName()},
                                       {QStringLiteral("fileName"), file.fileName()},
                                       {QStringLiteral("url"), QUrl::fromLocalFile(file.absoluteFilePath())}});
        }
    }
    std::stable_sort(shaders.begin() + 1, shaders.end(), [](const QVariant &left, const QVariant &right) {
        return QString::compare(left.toMap().value(QStringLiteral("name")).toString(),
                                right.toMap().value(QStringLiteral("name")).toString(), Qt::CaseInsensitive) < 0;
    });
    if (m_terminalShaders != shaders)
    {
        m_terminalShaders = shaders;
        Q_EMIT terminalShadersChanged();
    }
}

void Index::openDirectories(const QStringList &dirs, bool)
{
    openPaths(dirs);
}

void Index::openFiles(const QStringList &files, bool)
{
    openPaths(files);
}

void Index::activateWindow()
{
    if(m_qmlObject)
    {
        auto *window = m_qmlObject.data();
        if (window)
        {
            window->raise();
            window->requestActivate();
        }
    }
}

bool Index::isUrlOpen(const QString &url)
{
    for (const auto &window : std::as_const(m_windows))
    {
        if (!window)
            continue;
        bool value = false;
        QMetaObject::invokeMethod(window.data(), "isUrlOpen", Q_RETURN_ARG(bool, value), Q_ARG(QString, url));
        if (value)
        {
            m_qmlObject = window;
            return true;
        }
    }
    return false;
}

void Index::pasteIntoFolder()
{

}

void Index::changeUrl(const QUrl &)
{

}

void Index::slotTerminalDirectoryChanged(const QUrl &)
{

}

void Index::quit()
{
    QCoreApplication::quit();
}

void Index::openNewTab(const QUrl &)
{

}

void Index::openNewTabAndActivate(const QUrl &)
{

}

void Index::openWindow(const QString &url)
{
    openNewWindow(QUrl(url));
}

void Index::openNewWindow(const QUrl &url)
{
    createWindow(url.isEmpty() ? QStringList() : QStringList{url.toString()});
}

bool Index::receivesFling(QObject *window) const
{
    return m_qmlObject.data() == window;
}

bool Index::detachTabToNewWindow(const QUrl &url)
{
    return createWindow({url.toString()});
}

/* to be called to launch index with opening different paths */
void Index::openPaths(const QStringList &paths)
{
    QStringList urls = std::accumulate(paths.constBegin(), paths.constEnd(), QStringList(), [](QStringList list, const QString &path) -> QStringList {
        const auto url = QUrl::fromUserInput(path);
        if (url.isLocalFile())
        {
            if (FMStatic::isDir(url))
            {
                list << url.toString();
            }
            else
            {
                list <<  FMStatic::fileDir(url).toString();
            }
        }

        return list;
    });

    if(m_qmlObject)
        QMetaObject::invokeMethod(m_qmlObject.data(), "openDirs",
                                  Q_ARG(QVariant, urls));
}

void Index::setEngine(QQmlApplicationEngine *engine)
{
    m_engine = engine;
}

bool Index::createWindow(const QStringList &paths)
{
    if (!m_engine)
        return false;
    const auto previousCount = m_engine->rootObjects().size();
    m_engine->setInitialProperties({{QStringLiteral("initPaths"), paths}});
    m_engine->load(QUrl(QStringLiteral("qrc:/app/maui/index/main.qml")));
    if (m_engine->rootObjects().size() != previousCount + 1)
        return false;
    QObject *object = m_engine->rootObjects().last();
    if (!qobject_cast<QQuickWindow *>(object))
    {
        delete object;
        return false;
    }
    setQmlObject(object);
    return true;
}

void Index::setQmlObject(QObject *object)
{
    auto *window = qobject_cast<QQuickWindow *>(object);
    if (!window)
        return;
    m_qmlObject = window;
    m_windows.append(window);
    connect(window, &QQuickWindow::activeChanged, this, [this, window]() {
        if (window->isActive())
            m_qmlObject = window;
    });
    connect(window, &QQuickWindow::visibleChanged, this, [this, window]() {
        if (window->isVisible())
            return;
        if (m_engine && m_engine->incubationController() == window->incubationController())
        {
            m_engine->setIncubationController(nullptr);
            for (const auto &other : std::as_const(m_windows))
            {
                if (other && other.data() != window && other->isVisible())
                {
                    m_engine->setIncubationController(other->incubationController());
                    break;
                }
            }
        }
        window->deleteLater();
    });
    connect(window, &QObject::destroyed, this, [this, window]() {
        m_windows.removeIf([window](const auto &entry) { return !entry || entry.data() == window; });
        if (!m_qmlObject && !m_windows.isEmpty())
            m_qmlObject = m_windows.last();
    });
}

void Index::openTerminal(const QUrl &url, const QString &program)
{
    const QString terminalProgram = program.trimmed().isEmpty() ? QStringLiteral("/usr/bin/station") : program.trimmed();
    const QString workingDirectory = url.isLocalFile() ? url.toLocalFile() : QString();

    if (!QProcess::startDetached(terminalProgram, {}, workingDirectory))
    {
        qWarning() << "Failed to launch terminal executable" << terminalProgram << "for" << workingDirectory;
    }
}

QVariantList Index::quickPaths()
{
    FMH::MODEL_LIST paths;
    const auto appendQuickPlace = [&paths](const QString &path, const QString &fallbackLabel, const QString &fallbackIcon, const QString &color, const bool forceIcon = false)
    {
        if (path.isEmpty())
            return;

        const auto url = QUrl::fromLocalFile(path);
        auto info = FMStatic::getFileInfoModel(url);

        if (info.isEmpty())
        {
            info = FMH::MODEL {
                {FMH::MODEL_KEY::PATH, url.toString()},
                {FMH::MODEL_KEY::ICON, fallbackIcon},
                {FMH::MODEL_KEY::LABEL, fallbackLabel}
            };
        }

        if (forceIcon)
            info[FMH::MODEL_KEY::ICON] = fallbackIcon;

        info.insert(FMH::MODEL_KEY::TYPE, QStringLiteral("Quick"));
        info.insert(FMH::MODEL_KEY::COLOR, color);
        paths << info;
    };

    paths << FMH::MODEL {{FMH::MODEL_KEY::PATH, "overview:///"},
                        {FMH::MODEL_KEY::ICON, "computer"},
                        {FMH::MODEL_KEY::LABEL, i18n("Overview")},
                        {FMH::MODEL_KEY::TYPE, "Quick"},
                        {FMH::MODEL_KEY::COLOR, "green"}};

    appendQuickPlace(QDir(QStandardPaths::writableLocation(QStandardPaths::HomeLocation)).filePath(QStringLiteral("Applications")),
                     i18n("Applications"),
                     QStringLiteral("system-run"),
                     QStringLiteral("orange"),
                     true);

    paths << FMH::MODEL {{FMH::MODEL_KEY::PATH, "tags:///"},
                        {FMH::MODEL_KEY::ICON, "tag"},
                        {FMH::MODEL_KEY::LABEL, i18n("Tags")}, {FMH::MODEL_KEY::TYPE, "Quick"},
                        {FMH::MODEL_KEY::COLOR, "blue"}};

    const auto defaultPaths = FMStatic::getDefaultPaths();
    for (const auto &item : defaultPaths)
    {
        if (item[FMH::MODEL_KEY::PATH] == FMStatic::RootPath)
            continue;

        paths << item;
    }

    appendQuickPlace(QStandardPaths::writableLocation(QStandardPaths::TemplatesLocation),
                     i18n("Templates"),
                     QStringLiteral("folder-templates"),
                     QStringLiteral("orange"),
                     true);

    appendQuickPlace(QStandardPaths::writableLocation(QStandardPaths::PublicShareLocation),
                     i18n("Public"),
                     QStringLiteral("folder-publicshare"),
                     QStringLiteral("orange"),
                     true);

    return FMH::toMapList(paths);
}

QUrl Index::cameraPath()
{
    const static auto paths = QStringList{FMStatic::HomePath + "/DCIM/Camera", FMStatic::HomePath + "/Camera"};

    for (const auto &path : paths) {
        if (FMH::fileExists(path))
            return QUrl(path);
    }

    return QUrl();
}

QUrl Index::screenshotsPath()
{
    const static auto paths = QStringList{FMStatic::HomePath + "/DCIM/Screenshots", FMStatic::HomePath + "/Screenshots"};

    for (const auto &path : paths) {
        if (FMH::fileExists(path))
            return QUrl(path);
    }

    return QUrl();
}
