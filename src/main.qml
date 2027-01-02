// Copyright 2018-2020 Camilo Higuita <milo.h@aol.com>
// Copyright 2018-2020 Nitrux Latinoamericana S.C.
//
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick
import QtCore

import QtQuick.Controls
import QtQuick.Layouts

import org.mauikit.controls as Maui

import org.mauikit.filebrowsing as FB
import org.mauikit.archiver as Arc
import org.mauikit.share as Share
import org.mauikit.share.direct as Direct
import org.maui.index as Index

import "widgets"
import "widgets/views"
import "widgets/previewer"

Maui.ApplicationWindow
{
    id: root
    property var initPaths: []
    property var afterUnlock: null
    property bool closingAfterLock: false

    function accessSafeFolder(callback) {
        if (safeFolder.mountError) {
            root.notify("dialog-error", i18n("Safe Folder"), i18n("Index could not verify the Safe Folder mount."))
            return
        }
        if (!safeFolder.available) {
            root.notify("dialog-error", i18n("Safe Folder"), i18n("Install gocryptfs and FUSE 3 to use Safe Folder."))
            return
        }
        if (safeFolder.busy || safeFolder.locking)
            return
        if (!safeFolder.locked) {
            if (callback)
                callback()
            return
        }
        safeAuth.createObject(root, {continuation: callback}).open()
    }

    function moveSafeFiles(urls, exporting) {
        if (exporting)
            safeDestination.createObject(root, {sources: urls}).open()
        else
            accessSafeFolder(() => safeFolder.transfer(urls, ""))
    }

    Connections
    {
        target: safeFolder
        function onPrepareLock() {
            if (root.selectionBar && Array.from(root.selectionBar.uris).some(url => safeFolder.contains(url)))
                root.selectionBar.clear()
        }
        function onSourcesRemoved(urls) {
            if (!root.selectionBar)
                return
            for (const uri of Array.from(root.selectionBar.uris)) {
                if (urls.includes(String(uri)))
                    root.selectionBar.removeAtUri(uri)
            }
        }
        function onWarning(message) {
            root.notify("dialog-warning", i18n("Safe Folder"), message)
        }
        function onFinished(action, error) {
            const next = root.afterUnlock
            root.afterUnlock = null
            if (error.length) {
                root.closingAfterLock = false
                root.notify("dialog-error", i18n("Safe Folder"), error)
                return
            }
            if (action === "unlock" && next && !root.closingAfterLock)
                next()
            if (action === "transfer" || action === "change") {
                root.notify("object-locked", i18n("Safe Folder"), action === "transfer" ? i18n("Move complete.") : i18n("Passphrase changed."))
            }
            if (root.closingAfterLock) {
                root.closingAfterLock = false
                Qt.callLater(() => root.close())
            }
        }
    }

    Component
    {
        id: safeDestination
        FB.FileDialog
        {
            id: destinationDialog
            required property var sources
            singleSelection: true
            Component.onCompleted: {
                browser.settings.onlyDirs = true
                browser.settings.showThumbnails = Qt.binding(() => !safeFolder.contains(browser.currentPath) && appSettings.showThumbnails)
            }
            onUrlsSelected: urls => {
                if (urls.length === 1 && !safeFolder.locked)
                    safeFolder.transfer(sources, urls[0])
            }
            onClosed: destroy()
            Connections {
                target: safeFolder
                function onPrepareLock() { destinationDialog.close() }
            }
        }
    }

    Maui.InfoDialog
    {
        id: unverifiedClose
        property bool acknowledged: false
        title: i18n("Close Index anyway?")
        message: i18n("Index cannot verify that Safe Folder is locked. Its files may remain accessible after Index closes.")
        standardButtons: Dialog.Yes | Dialog.Cancel
        onAccepted: {
            acknowledged = true
            root.close()
            acknowledged = false
        }
    }

    Component
    {
        id: safeAuth
        Maui.InfoDialog
        {
            id: auth
            Connections {
                target: safeFolder
                function onPrepareLock() { auth.close() }
            }
            property bool changing: false
            property var continuation: null
            readonly property bool creating: !safeFolder.initialized
            title: changing ? i18n("Change Passphrase") : creating ? i18n("Set up Safe Folder") : i18n("Unlock Safe Folder")
            readonly property string passphraseWarning: i18n("If you forget your passphrase, you may permanently lose access to your files.")
            message: changing ? passphraseWarning : ""
            padding: 0
            spacing: Maui.Style.space.small
            width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
            height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
            Binding
            {
                target: auth.contentItem
                property: "rightPadding"
                value: Maui.Style.contentMargins + auth.contentItem.effectiveScrollBarWidth
            }
            Binding
            {
                target: auth.footer
                property: "padding"
                value: Maui.Style.contentMargins
            }
            standardButtons: Dialog.Apply | Dialog.Cancel
            Component.onCompleted: {
                const button = standardButton(Dialog.Apply)
                button.text = changing ? i18n("Change") : creating ? i18n("Create") : i18n("Unlock")
                button.enabled = Qt.binding(() => !safeFolder.busy && secret.text.length > 0
                    && (!changing || currentSecret.text.length > 0)
                    && (!(creating || changing) || (secret.text.length >= 12 && secret.text === confirmSecret.text)))
            }
            onOpened: (changing ? currentSecret : secret).forceActiveFocus()
            onApplied: {
                confirmSecret.clear()
                root.afterUnlock = continuation
                safeFolder.authenticate(changing ? currentSecret.text : secret.text, changing ? secret.text : "")
                close()
            }
            onAboutToHide: {
                currentSecret.clear()
                secret.clear()
                confirmSecret.clear()
            }
            onClosed: destroy()

            Maui.FlexSectionItem
            {
                Layout.fillWidth: true
                visible: auth.creating && !auth.changing
                flat: false
                iconSource: "emblem-warning"
                label1.text: i18n("Keep your passphrase safe")
                label2.text: auth.passphraseWarning
                label2.wrapMode: Text.Wrap
            }

            Maui.FlexSectionItem
            {
                Layout.fillWidth: true
                visible: auth.creating && !auth.changing
                flat: false
                iconSource: "emblem-warning"
                label1.text: i18n("Protecting your privacy")
                label2.text: i18n("Moving files to Safe Folder may leave behind previously generated thumbnails, search index entries, or copies created by other applications.")
                label2.wrapMode: Text.Wrap
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                visible: auth.changing
                label1.text: i18n("Current passphrase")
                label2.text: i18n("Enter the passphrase you use to unlock Safe Folder.")
                Maui.PasswordField
                {
                    id: currentSecret
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase
                    echoMode: TextInput.Password
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Passphrase")
                label2.text: auth.creating || auth.changing ? i18n("Use a unique passphrase of at least 12 characters.") : i18n("Enter your Safe Folder passphrase.")
                Maui.PasswordField
                {
                    id: secret
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase
                    echoMode: TextInput.Password
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                visible: auth.creating || auth.changing
                label1.text: i18n("Confirm passphrase")
                label2.text: i18n("Enter the same passphrase again.")
                Maui.PasswordField
                {
                    id: confirmSecret
                    Layout.fillWidth: true
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase
                    echoMode: TextInput.Password
                }
            }
        }
    }
    title: currentTab ? currentTab.title : ""
    color: "transparent"
    background: null

    Maui.Handy.singleClick: Maui.Handy.hasTransientTouchInput

    property QtObject tagsDialog : null
    property var pendingNetworkServer: null
    property string initialNetworkRefreshBasePath: ""
    property bool networkAuthenticationErrorNotified: false

    Timer
    {
        id: _initialNetworkRefreshTimer
        interval: 250
        repeat: false
        onTriggered:
        {
            const list = root.currentBrowser ? root.currentBrowser.currentFMList : null
            const basePath = root.initialNetworkRefreshBasePath
            root.initialNetworkRefreshBasePath = ""
            if (!list || !basePath)
                return

            let currentPath = String(list.path)
            while (currentPath.endsWith("/"))
                currentPath = currentPath.substring(0, currentPath.length - 1)
            if (currentPath !== basePath && !currentPath.startsWith(basePath + "/"))
                return

            list.refresh()
        }
    }

    readonly property alias selectionBar : _browserView.selectionBar
    readonly property alias pathBar: _headBarMiddleLoader.item

    readonly property int fileBrowsingTabCount: _browserView.browserList.count
    readonly property int fileBrowsingPaneCount: currentTab ? currentTab.count : 0
    readonly property alias currentTab : _browserView.currentTab
    readonly property alias currentSplit : _browserView.currentSplit
    readonly property FB.FileBrowser currentBrowser : currentSplit.browser

    readonly property alias appSettings : settings
    readonly property url terminalShader:
    {
        const shaders = inx.terminalShaders
        for (let i = 0; i < shaders.length; ++i)
            if (shaders[i].fileName === appSettings.terminalShaderFile)
                return shaders[i].url
        return ""
    }

    Share.ShareSheet
    {
        id: _shareSheet
        storageSession: sharedStorage
        discovery: flingNearby
        canReceiveNearby: () => flingNearby.visibility !== Direct.NearbyDiscovery.Hidden && inx.receivesFling(root)
        Component.onCompleted: {
            if ("transferOperations" in direct && typeof FB.FileOperation.trackTransfer === "function")
                direct.transferOperations = FB.FileOperation
            if ("defaultDestination" in direct)
                direct.defaultDestination = Qt.binding(() => appSettings.flingDestination)
            if ("uploadLimit" in direct)
                direct.uploadLimit = Qt.binding(() => appSettings.flingUploadLimit)
            if ("downloadLimit" in direct)
                direct.downloadLimit = Qt.binding(() => appSettings.flingDownloadLimit)
            if ("stunEnabled" in direct)
                direct.stunEnabled = Qt.binding(() => appSettings.flingStunEnabled)
            if ("stunServer" in direct)
                direct.stunServer = Qt.binding(() => appSettings.flingStunServer)
            if ("localSendNotice" in _shareSheet)
                localSendNotice = firewallNotice
            if ("localNetworkNotice" in direct)
                direct.localNetworkNotice = firewallNotice
            if ("internetNetworkNotice" in direct)
                direct.internetNetworkNotice = firewallNotice
        }
        readonly property Component firewallNotice: Component {
            Maui.FlexSectionItem {
                property var access: null
                Component.onCompleted: {
                    if ("localSendDialog" in _shareSheet && _shareSheet.localSendDialog.visible) {
                        access = localSendFirewall
                        access.timeoutMinutes = flingFirewall.timeoutMinutes
                        access.watch(true)
                        return
                    }
                    const listener = _shareSheet.direct.internet ? _shareSheet.direct.listener : null
                    access = listener ? flingFirewall.internetAccess(listener.port, listener.protocol,
                                                                   listener.family, listener.seconds) : flingFirewall
                    if (access)
                        access.watch(true)
                }
                Component.onDestruction: if (access) access.watch(false)
                enabled: !!access && access.message.length > 0
                flat: false
                iconSource: "emblem-warning"
                label1.text: i18n("Firewall access")
                label2.text: access ? access.message : ""
                label2.wrapMode: Text.Wrap
                Button {
                    visible: !!access && access.canRequest
                    text: access && access.needsCheck ? i18n("Retry") : i18n("Allow")
                    onClicked: access.allow()
                }
            }
        }
        openFolder: folder => root.openTab(folder.toString())
        uploadFile: (device, folder, url) => sharedFiles.upload(device, folder, "", url)
    }

    FB.FileOperationDialog
    {
        id: _fileOperationDialog
        parent: _stackView
        anchorItem: _fileOperationIndicator
        replaceConflicts: appSettings.replaceConflicts
        onClosed: root.restoreBrowserFocus()
    }

    Component
    {
        id: _networkDialogComponent

        Maui.InfoDialog
        {
            id: networkDialog
            padding: 0
            spacing: Maui.Style.space.small
            width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
            height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
            Binding
            {
                target: networkDialog.contentItem
                property: "rightPadding"
                value: Maui.Style.contentMargins + networkDialog.contentItem.effectiveScrollBarWidth
            }
            Binding
            {
                target: networkDialog.footer
                property: "padding"
                value: Maui.Style.contentMargins
            }
            title: editServer ? i18n("Edit Server") : credentialsOnly ? i18n("Enter Server Credentials") : i18n("Connect to Server")
            standardButtons: Dialog.Ok | Dialog.Cancel
            Component.onCompleted:
            {
                const connectButton = standardButton(Dialog.Ok)
                connectButton.text = editServer ? i18n("Save") : i18n("Connect")
                connectButton.enabled = Qt.binding(() => addressField.text.trim().length > 0
                    && protocolCombo.currentIndex >= 0)
                if (initialProtocol.length)
                    protocolCombo.currentIndex = ["smb", "sftp", "ftp", "dav"].indexOf(initialProtocol)
                addressField.text = initialAddress
                usernameField.text = initialUsername
                rememberPassword = initialRememberPassword
            }

            property string initialProtocol: ""
            property string initialAddress: ""
            property string initialUsername: ""
            property bool credentialsOnly: false
            property bool initialRememberPassword: false
            property int openTarget: 0
            property bool editServer: false
            property var editingServer: null
            property bool rememberPassword: false
            property string selectedProtocol: ["smb", "sftp", "ftp", "dav"][protocolCombo.currentIndex]

            function connectToServer()
            {
                let host = addressField.text.trim()
                if (!host.length)
                    return

                const schemeSeparator = host.indexOf("://")
                if (schemeSeparator >= 0)
                    host = host.substring(schemeSeparator + 3)

                const credentialsSeparator = host.lastIndexOf("@")
                if (credentialsSeparator >= 0)
                    host = host.substring(credentialsSeparator + 1)

                const server = ({protocol: networkDialog.selectedProtocol, address: host, username: usernameField.text.trim()})
                const password = passwordField.text
                if (networkDialog.editServer)
                {
                    root.updateNetworkServer(networkDialog.editingServer, server)
                    if (server.username.length > 0 && password.length > 0)
                        Index.NetworkPasswordManager.prepare(server.protocol, server.address, server.username, password)
                    if (server.username.length > 0 && networkDialog.rememberPassword && password.length > 0)
                        Index.NetworkPasswordManager.save(server.protocol, server.address, server.username, password)
                    else if (server.username.length > 0 && !networkDialog.rememberPassword)
                        Index.NetworkPasswordManager.remove(server.protocol, server.address, server.username)
                    networkDialog.close()
                    return
                }
                if (server.username.length > 0)
                    Index.NetworkPasswordManager.prepare(server.protocol, server.address, server.username, password)
                if (rememberPassword && server.username.length > 0)
                    Index.NetworkPasswordManager.save(server.protocol, server.address, server.username, password)
                if (networkDialog.openTarget === 0)
                    root.pendingNetworkServer = ({protocol: server.protocol, address: server.address, username: server.username, rememberPassword: rememberPassword, path: server.protocol + "://" + server.address})
                const url = root.networkServerUrl(server)
                root.openNetworkUrl(url, networkDialog.openTarget)
                networkDialog.close()
            }

            onAccepted: networkDialog.connectToServer()
            onRejected: networkDialog.close()
            onClosed: networkDialog.destroy()

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Protocol")
                label2.text: i18n("Choose how to access the server.")
                label2.wrapMode: Text.Wrap

                ComboBox
                {
                    id: protocolCombo
                    Layout.fillWidth: true
                    model: [i18n("SMB"), i18n("SFTP"), i18n("FTP"), i18n("WebDAV")]
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Server address")
                label2.text: i18n("Include a shared folder or path when needed.")
                label2.wrapMode: Text.Wrap

                Maui.TextField
                {
                    id: addressField
                    Maui.Controls.status: text.trim().length > 0 ? Maui.Controls.Normal : Maui.Controls.Negative
                    Maui.Controls.subtitle: text.trim().length > 0 ? "" : i18n("Enter a server address.")
                    Layout.fillWidth: true
                    placeholderText: i18n("server.example.com/share")
                    inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Username")
                label2.text: i18n("Leave blank if the server allows anonymous access.")
                label2.wrapMode: Text.Wrap

                Maui.TextField
                {
                    id: usernameField
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData
                    Layout.fillWidth: true
                    placeholderText: i18n("Username")
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Password")
                label2.text: i18n("Enter the password for this account.")
                label2.wrapMode: Text.Wrap

                Maui.PasswordField
                {
                    id: passwordField
                    inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhHiddenText | Qt.ImhSensitiveData
                    Layout.fillWidth: true
                    placeholderText: i18n("Password")
                    echoMode: TextInput.Password
                    actions: []
                    passwordMaskDelay: 0
                }
            }

            Maui.FlexSectionItem
            {
                flat: true
                wide: false
                leftPadding: 0
                rightPadding: 0
                label1.text: i18n("Remember password")
                label2.text: i18n("Store this server password in the system Secret Service.")
                label2.wrapMode: Text.Wrap

                Switch
                {
                    checkable: true
                    checked: networkDialog.rememberPassword
                    onToggled: networkDialog.rememberPassword = checked
                }
            }
        }
    }

    Component
    {
        id: _disconnectDialogComponent

        Maui.InfoDialog
        {
            id: disconnectDialog
            padding: 0
            spacing: Maui.Style.space.small
            width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
            height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
            Binding
            {
                target: disconnectDialog.contentItem
                property: "rightPadding"
                value: Maui.Style.contentMargins + disconnectDialog.contentItem.effectiveScrollBarWidth
            }
            Binding
            {
                target: disconnectDialog.footer
                property: "padding"
                value: Maui.Style.contentMargins
            }
            property var server: null
            title: server ? i18n("Remove Server") : i18n("Disconnect from Server")
            message: server ? i18n("Do you want to remove this server from the Network view?") : i18n("Do you want to disconnect from this server?")
            standardButtons: Dialog.Discard | Dialog.Cancel
            Component.onCompleted: standardButton(Dialog.Discard).text = server ? i18n("Remove") : i18n("Disconnect")

            onDiscarded:
            {
                if (server)
                    root.removeNetworkServer(server)
                else
                    root.currentBrowser.openFolder("remote:/")
                disconnectDialog.close()
            }

            onRejected: disconnectDialog.close()
            onClosed: disconnectDialog.destroy()
        }
    }

    Connections
    {
        target: root.currentBrowser ? root.currentBrowser.currentFMList : null

        function onStatusChanged()
        {
            if (!root.pendingNetworkServer || !target)
                return

            const server = root.pendingNetworkServer
            const expectedPath = String(server.path).replace(/\/+$/, "")
            const targetPath = String(target.path).replace(/\/+$/, "")
            const pathMatchesServer = targetPath === expectedPath || targetPath.startsWith(expectedPath + "/")
            if (!pathMatchesServer)
                return

            const connectionFailed = target.status.code === FB.PathStatus.ERROR
                                     || (target.status.code === FB.PathStatus.READY
                                         && target.status.empty
                                         && target.count <= 0)

            if (connectionFailed)
            {
                _initialNetworkRefreshTimer.stop()
                root.initialNetworkRefreshBasePath = ""
                if (!root.networkAuthenticationErrorNotified)
                {
                    root.networkAuthenticationErrorNotified = true
                    root.notify("dialog-error", i18n("Connection failed"), i18n("The server rejected the credentials or could not be reached."))
                    Qt.callLater(() => root.networkAuthenticationErrorNotified = false)
                }
                root.handleNetworkAuthenticationFailure(String(target.path))
                root.pendingNetworkServer = null
                return
            }

            if (target.status.code === FB.PathStatus.READY)
            {
                root.pendingNetworkServer = null
                root.addNetworkServer(server.protocol, server.address, server.username)
                root.initialNetworkRefreshBasePath = expectedPath
                _initialNetworkRefreshTimer.restart()
            }
        }

        function onAuthenticationError()
        {
            const path = target ? String(target.path) : ""
            if (!root.networkAuthenticationErrorNotified)
            {
                root.networkAuthenticationErrorNotified = true
                root.notify("dialog-error", i18n("Authentication failed"), i18n("The server rejected the password."))
                Qt.callLater(() => root.networkAuthenticationErrorNotified = false)
            }
            root.handleNetworkAuthenticationFailure(path)
        }

        function onWarning(message)
        {
            if (!message || !root.currentBrowser || !root.currentBrowser.isRemoteConnection || root.networkAuthenticationErrorNotified)
                return

            root.notify("dialog-error", i18n("Server error"), message)
        }
    }

    property alias currentTabIndex : _browserView.currentTabIndex
    property bool selectionMode: false
    function resolveFooterBar()
    {
        const footerContainerChild = resolveFooterContainerChild()

        return footerContainerChild && footerContainerChild.item ? footerContainerChild.item : footerContainerChild
    }

    function resolveFooterContainerChild()
    {
        return _pageLayout && _pageLayout.footerContainer && _pageLayout.footerContainer.visibleChildren.length > 0
                ? _pageLayout.footerContainer.visibleChildren[0]
                : null
    }

    function setSidebarVisible(visible)
    {
        settings.sidebarVisible = visible

        if (settings.sync)
            settings.sync()

    }

    function ensureFooterBarHeight(reason)
    {
        if (!_pageLayout || !_pageLayout.split || _pageLayout.splitIn !== ToolBar.Footer)
            return

        const footerBar = resolveFooterBar()
        if (!footerBar)
            return

        footerBar.preferredHeight = root.isWide ? Maui.Style.rowHeightAlt : Maui.Style.rowHeight
        footerBar.position = ToolBar.Footer
        footerBar.topPadding = root.isWide ? Maui.Style.defaultPadding : Maui.Style.space.small
        footerBar.bottomPadding = root.isWide ? Maui.Style.defaultPadding : Maui.Style.space.small
    }

    onWidthChanged:
    {
        Qt.callLater(() => ensureFooterBarHeight("root width changed"))
    }

    onHeightChanged:
    {
        Qt.callLater(() => ensureFooterBarHeight("root height changed"))
    }

    onCurrentBrowserChanged:
    {
        Qt.callLater(() => ensureFooterBarHeight("currentBrowser changed"))
    }

    onPathBarChanged:
    {
        Qt.callLater(() => ensureFooterBarHeight("pathBar changed"))
    }

    Timer
    {
        id: _footerStartupTimer
        repeat: true
        running: true
        interval: 250
        property int ticks: 0
        onTriggered:
        {
            root.ensureFooterBarHeight("startup tick " + ticks)
            ticks++
            if (ticks >= 12)
                stop()
        }
    }

    Maui.WindowBlur
    {
        view: root
        geometry: Qt.rect(0, 0, root.width, root.height)
        windowRadius: Maui.Style.radiusV
        enabled: true
    }

    Rectangle
    {
        anchors.fill: parent
        color: Maui.Theme.backgroundColor
        opacity: 0.76
        radius: Maui.Style.radiusV
    }

    Maui.Notify
    {
        id: _notifyOperation
        componentName: "org.kde.index"
        eventId: "fileOperation"
    }

    Settings
    {
        id: settings
        category: "Browser"

        property bool showHiddenFiles: false
        property bool showThumbnails: true
        property bool previewFiles : Maui.Handy.isMobile
        property bool restoreSession:  false
        property bool overviewStart : false
        property bool deleteToTrash: true
        property bool replaceConflicts: false
        property var networkServers: []
        property url flingDestination: ""
        property bool flingLinkedLimits: false
        property int flingSavedUpload: 0
        property int flingSavedDownload: 0
        property int flingUploadLimit: 0
        property int flingDownloadLimit: 0
        property bool flingStunEnabled: true
        property string flingStunServer: ""

        property int viewType : FB.FMList.LIST_VIEW
        property int listSize : 0 // s-m-l-x-xl
        property int gridSize : 3 // s-m-l-x-xl

        property var lastSession : [[({'path': FB.FM.homePath()})]]
        property int lastTabIndex : 0

        property bool quickSidebarSection : true
        property bool showStoragePartitions : false
        property string sidebarSections: "13, 1, 3, 2"

        function sidebarSectionOrder()
        {
            return [
                FB.FMList.BOOKMARKS_PATH,
                FB.FMList.REMOTE_PATH,
                FB.FMList.REMOVABLE_PATH,
                FB.FMList.DRIVES_PATH]
        }

        function sidebarSectionsToArray(sections)
        {
            if (!sections)
                return []

            if (Array.isArray(sections))
                return sections.map(section => Number(section)).filter(section => !Number.isNaN(section))

            const text = String(sections).trim()
            if (!text.length || text.startsWith("@"))
                return []

            const matches = text.match(/\d+/g) || []
            return matches.map(section => Number(section)).filter(section => !Number.isNaN(section))
        }

        function sidebarSectionsToString(sections)
        {
            return normalizeSidebarSections(sections).join(", ")
        }

        function normalizeSidebarSections(sections)
        {
            const source = sidebarSectionsToArray(sections)
            const normalized = []
            const order = sidebarSectionOrder()

            for (const candidate of order)
            {
                if (source.includes(candidate))
                    normalized.push(candidate)
            }

            if (!normalized.includes(FB.FMList.DRIVES_PATH))
                normalized.push(FB.FMList.DRIVES_PATH)

            return normalized
        }

        function hasSidebarSection(section)
        {
            return normalizeSidebarSections(sidebarSections).indexOf(Number(section)) >= 0
        }


        property alias sideBarWidth : _sideBarView.sideBar.preferredWidth

        property bool dirConf : true
        property bool globalViewType: false
        property bool syncTerminal: true
        property bool autoPlayPreviews: true
        property font terminalFont: Maui.Style.monospacedFont
        property string terminalColorScheme: "Maui-Dark"
        property string terminalShaderFile: ""
        property string terminalExecutable: "/usr/bin/station"
        property bool showActionsBar: true
        property bool sidebarVisible: true
        property string lastUsedTag
        property bool floatyUI : root.isWide
        property bool windowTranslucency : true
    }

    Settings
    {
        id: sortSettings
        category: "Sorting"
        property bool foldersFirst: true
        property int sortBy: FB.FMList.LABEL
        property int sortOrder: Qt.AscendingOrder
        property bool group: false
    }

    onClosing: (close) =>
               {
                   if (!safeFolder.canClose(unverifiedClose.acknowledged)) {
                       close.accepted = false
                       if (!safeFolder.busy && safeFolder.mountError) {
                           root.closingAfterLock = false
                           unverifiedClose.open()
                           return
                       }
                       if (!root.closingAfterLock)
                           root.notify("object-locked", i18n("Safe Folder"), i18n("Waiting for Safe Folder operations to finish."))
                       root.closingAfterLock = true
                       return
                   }
                   close.accepted = !settings.restoreSession
                   var tabs = []

                   for(var i = 0; i < _browserView.browserList.count; i ++)
                   {
                       const tab = _browserView.browserList.contentModel.get(i)
                       var tabPaths = []

                       for(var j = 0; j < tab.model.count; j++)
                       {
                           const browser = tab.model.get(j)
                           const tabMap = {'path': safeFolder.contains(browser.currentPath) ? FB.FM.homePath() : browser.currentPath}
                           tabPaths.push(tabMap)

                       }

                       tabs.push(tabPaths)
                   }

                   settings.lastSession = tabs
                   settings.lastTabIndex = currentTabIndex

                   close.accepted = true
               }

    ///////Actions
    Action
    {
        id: _newTabAction
        icon.name: "tab-new"
        text: i18n("New Tab")
        onTriggered: root.openTab(currentBrowser.currentPath)
    }

    Action
    {
        id: _viewHiddenAction
        icon.name: "view-hidden"
        text: i18n("View Hidden")
        checkable: true
        checked: settings.showHiddenFiles
        onTriggered: settings.showHiddenFiles = !settings.showHiddenFiles
    }

    Action
    {
        id: _splitViewAction
        text: i18n("Split View")
        icon.name: currentTab.orientation === Qt.Horizontal ? "view-split-left-right" : "view-split-top-bottom"
        checked: currentTab.count === 2
        enabled: !currentBrowser || FB.FMList.MILLER_VIEW === undefined || currentBrowser.viewType !== FB.FMList.MILLER_VIEW
        checkable: true
        onTriggered: toogleSplitView()
    }

    Action
    {
        id: _showTerminalAction
        text: i18n("Terminal")
        enabled: currentTab && currentTab.currentItem ? currentTab.currentItem.supportsTerminal : false
        icon.name: "utilities-terminal"
        checked : currentTab && currentBrowser ? currentTab.currentItem.terminalVisible : false
        checkable: true

        onTriggered: currentTab.currentItem.toogleTerminal()
    }

    Component
    {
        id: _tagsDialogComponent

        FB.TagsDialog
        {
            Maui.Notification
            {
                id: _taggedNotification
                iconName: "dialog-info"
                title: i18n("Tagged")
                message: i18n("File was tagged successfully")

                Action
                {
                    property string tag
                    id: _openTagAction
                    text: tag
                    onTriggered:
                    {
                        openTab("tags:///"+tag)
                    }
                }
            }

            taglist.strict: false
            composerList.strict: false
            onClosed: root.restoreBrowserFocus()

            onTagsReady: (tags) =>
                         {
                             if(tags.length === 1)
                             {
                                 _openTagAction.tag = tags[0]
                                 _taggedNotification.dispatch()
                             }

                             settings.lastUsedTag = tags.length > 0 ? tags[0] : ""

                             if(root.currentBrowser && root.currentBrowser.currentFMList)
                                 root.currentBrowser.currentFMList.refresh()
                         }
        }
    }

    Component
    {
        id: _openWithDialogComponent
        FB.OpenWithDialog
        {
            id: openWithDialog
            Connections {
                target: safeFolder
                function onPrepareLock() {
                    if (Array.from(openWithDialog.urls).some(url => safeFolder.contains(url)))
                        openWithDialog.close()
                }
            }
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _configDialogComponent
        SettingsDialog
        {
            flingDiagnostic: _shareSheet.direct.connectionDiagnostic
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _shortcutsDialogComponent
        ShortcutsDialog
        {
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _extractDialogComponent

        Arc.ExtractDialog
        {
            destination:  currentBrowser.currentPath
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _compressDialogComponent

        Arc.NewArchiveDialog
        {
            id: _compressDialog
            destination: currentBrowser.currentPath
            onDone: _compressDialog.compress()
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _previewerComponent

        PreviewerDialog
        {
            onClosed:
            {
                root.restoreBrowserFocus()
                destroy()
            }
        }
    }

    Component
    {
        id: _browserComponent
        BrowserLayout {}
    }

    // Maui.NotifyAction
    // {
    //     id: _extractionFinishedAction
    //     text: i18n("Open folder")
    // }

    // Index.CompressedFile
    // {
    //     id: _compressedFile

    //     onExtractionFinished:
    //     {
    //         _notifyOperation.title = i18n("Extracted")
    //         _notifyOperation.message = i18n("File was extracted")
    //         _notifyOperation.defaultAction = _extractionFinishedAction
    //         _notifyOperation.iconName = "application-x-archive"
    //         _notifyOperation.send()
    //     }
    // }

    property string pendingSharedDevice: ""
    property int sharedModifiers: Qt.NoModifier

    function sharedDeviceStatus(device) {
        return device.connected ? i18n("Connected") : device.connecting ? i18n("Connecting…")
            : device.discovered ? i18n("Available") : i18n("Offline")
    }

    function sharedDeviceColor(device) {
        return device.connected ? "#27AE60" : device.connecting ? "#F67400"
            : device.discovered ? "#21B9FF" : "#8A8A8A"
    }

    function openSharedDevice(peer, modifiers) {
        const device = sharedStorage.devices.find(entry => entry.id === peer)
        if (!device || !sharedStorage.enabled)
            return
        pendingSharedDevice = ""
        if (device.connected) {
            placesSidebar.openPlace("shared:/" + peer, {modifiers: modifiers})
        } else if (!device.connecting && !device.discovered) {
            root.notify("network-offline", device.name, i18n("Offline"))
        } else {
            pendingSharedDevice = peer
            sharedModifiers = modifiers
            if (!device.connecting && !sharedStorage.connectDevice(peer)) {
                pendingSharedDevice = ""
                root.notify("dialog-error", i18n("Storage Sharing"), i18n("Connection failed. Verify both device IDs and network settings."))
            }
        }
    }

    Connections
    {
        target: sharedStorage
        function onDevicesChanged() {
            const peer = root.pendingSharedDevice
            if (!peer)
                return
            const device = sharedStorage.devices.find(entry => entry.id === peer)
            if (!device || !sharedStorage.enabled)
                root.pendingSharedDevice = ""
            else if (device.connected)
                root.openSharedDevice(peer, root.sharedModifiers)
        }
        function onConnectionFailed(id) {
            if (root.pendingSharedDevice === id) {
                root.pendingSharedDevice = ""
                root.notify("dialog-error", i18n("Storage Sharing"), i18n("Connection failed. Verify both device IDs and network settings."))
            }
        }
    }

    Connections
    {
        target: sharedFiles
        function onCompleted(device, file, preview) {
            if (preview)
                root.openPreview(file.toString())
            else if (file.toString())
                root.notify("download", i18n("Download Complete"), sharedFiles.localPath(file))
        }
        function onFailed(device) {
            root.notify("dialog-error", i18n("Storage Sharing"), i18n("The file transfer did not complete."))
        }
    }

    Maui.SideBarView
    {
        id: _sideBarView
        anchors.fill: parent
        sideBar.preferredWidth: Maui.Style.units.gridUnit * 12
        sideBar.minimumWidth: Maui.Style.units.gridUnit * 12
        sideBar.animationDuration: Maui.Style.units.longDuration
        Maui.Theme.colorSet: Maui.Theme.Window

        background: null

        sideBar.autoShow: true
        sideBar.floats: sideBar.collapsed
        sideBar.autoHide: true
        sideBarContent: Item
        {
            anchors.fill: parent
            anchors.margins: Maui.Style.contentMargins
            anchors.rightMargin: 0

            PlacesSideBar
            {
                id: placesSidebar
                focus: false
                focusPolicy: Qt.NoFocus
                anchors.fill: parent
                anchors.rightMargin: 0
                onLoaded: item.contentItem.footer = sharedDevices
            }

            Component
            {
                id: sharedDevices

                Column
                {
                    width: ListView.view.width
                    topPadding: sharedStorage.devices.length ? ListView.view.spacing : 0
                    spacing: Maui.Style.defaultSpacing

                    Maui.SectionHeader
                    {
                        width: parent.width
                        visible: sharedStorage.devices.length > 0
                        text1: i18n("Shared")
                        label1.font.weight: Font.Bold
                        label1.opacity: 1
                        label2.visible: false
                    }

                    Repeater
                    {
                        model: sharedStorage.devices

                        delegate: Maui.ListDelegate
                        {
                            required property var modelData
                            width: parent.width
                            iconSize: Maui.Style.iconSize
                            iconName: "computer"
                            labelVisible: true
                            iconVisible: true
                            isCurrentItem: false
                            label: modelData.name
                            template.label1.textFormat: Text.PlainText
                            label2: sharedStorage.enabled ? "" : i18n("Enable sharing on both devices.")
                            enabled: sharedStorage.enabled
                            id: sharedDevice
                            readonly property string statusText: root.sharedDeviceStatus(modelData)
                            Accessible.description: statusText
                            ToolTip.text: statusText

                            template.content: Item
                            {
                                implicitWidth: Maui.Style.iconSize
                                implicitHeight: implicitWidth

                                Rectangle
                                {
                                    anchors.centerIn: parent
                                    width: Maui.Style.iconSizes.small
                                    height: width
                                    radius: width / 2
                                    color: root.sharedDeviceColor(sharedDevice.modelData)
                                }
                            }

                            onClicked: mouse => root.openSharedDevice(modelData.id, mouse.modifiers)
                        }
                    }
                }
            }
        }

        Connections
        {
            target: _sideBarView.sideBar

            function onOpened()
            {
                root.setSidebarVisible(true)
            }

            function onClosed()
            {
                root.setSidebarVisible(false)
            }

        }

        Maui.PageLayout
        {
            id: _pageLayout
            anchors.fill: parent
            clip: true
            headerContainer.visible: !_browserView.browserList.overviewMode
            footerContainer.visible: !_browserView.browserList.overviewMode

            split: width < 800
            splitIn: ToolBar.Footer

            altHeader: Maui.Handy.isMobile
            Maui.Controls.showCSD: true

            headBar.forceCenterMiddleContent: true
            headBar.preferredHeight: root.isWide ? Maui.Style.rowHeightAlt : Maui.Style.rowHeight
            headBar.topPadding: root.isWide ? Maui.Style.defaultPadding : Maui.Style.space.small
            headBar.bottomPadding: root.isWide ? Maui.Style.defaultPadding : Maui.Style.space.small
            headerMargins: Maui.Handy.isMobile ? 0 : Maui.Style.contentMargins
            footerMargins: headerMargins

            Maui.Theme.colorSet: Maui.Theme.View
            background: null

            onSplitChanged:
            {
                Qt.callLater(() => root.ensureFooterBarHeight("pageLayout split changed"))
            }

            onWidthChanged:
            {
                Qt.callLater(() => root.ensureFooterBarHeight("pageLayout width changed"))
            }

            onHeightChanged:
            {
                Qt.callLater(() => root.ensureFooterBarHeight("pageLayout height changed"))
            }

            Component
            {
                id: _historyActionsComponent
                Maui.ToolActions
                {
                    autoExclusive: false
                    checkable: false
                    display: ToolButton.IconOnly

                    Action
                    {
                        icon.name: "go-previous"
                        onTriggered: root.currentBrowser.goBack()
                    }

                    Action
                    {
                        icon.name: "go-next"
                        onTriggered: root.currentBrowser.goForward()
                    }
                }
            }

            Component
            {
                id: _millerHistoryActionsComponent
                Maui.ToolActions
                {
                    autoExclusive: false
                    checkable: false
                    display: ToolButton.IconOnly

                    Action
                    {
                        icon.name: "go-previous"
                        onTriggered: root.currentBrowser.goBack()
                    }

                    Action
                    {
                        text: i18n("Go Up")
                        icon.name: "go-up"
                        onTriggered: root.currentBrowser.goUp()
                    }

                    Action
                    {
                        icon.name: "go-next"
                        onTriggered: root.currentBrowser.goForward()
                    }
                }
            }

            leftContent:  [

                Loader
                {
                    id: _sidebarToggleLoader
                    asynchronous: true
                    active: !!_sideBarView.sideBar
                    visible: active

                    sourceComponent: ToolButton
                    {
                        icon.name: _sideBarView.sideBar.visible ? "sidebar-collapse" : "sidebar-expand"
                        onClicked:
                        {
                            const nextVisible = !_sideBarView.sideBar.visible
                            root.setSidebarVisible(nextVisible, "header toggle")

                            if (nextVisible)
                                _sideBarView.sideBar.open()
                            else
                                _sideBarView.sideBar.close()
                        }
                        id: _sidebarToggleButton
                        checked: sidebarOpen
                        property bool sidebarOpen: _sideBarView.sideBar.visible

                        Connections {
                            target: _sideBarView.sideBar
                            function onOpened() { _sidebarToggleButton.sidebarOpen = true }
                            function onClosed() { _sidebarToggleButton.sidebarOpen = false }
                        }
                        ToolTip.delay: 1000
                        ToolTip.timeout: 5000
                        ToolTip.visible: hovered
                        ToolTip.text: i18n("Toggle Sidebar")
                    }
                },

                ToolSeparator
                {
                    visible: _sidebarToggleLoader.active
                    topPadding: 10
                    bottomPadding: 10
                },

                Loader
                {
                    id: _overviewBackLoader
                    asynchronous: true
                    active: _stackView.depth > 1
                    visible: active

                    sourceComponent: ToolButton
                    {
                        icon.name: "go-previous"
                        display: ToolButton.IconOnly
                        onClicked: _stackView.pop()
                    }
                },

                Loader
                {
                    id: _historyActionsLoader
                    asynchronous: false
                    active: _stackView.depth === 1 && !!root.currentBrowser
                    visible: active
                    sourceComponent: root.currentBrowser
                                     && root.currentBrowser.viewType === FB.FMList.MILLER_VIEW
                                     ? _millerHistoryActionsComponent
                                     : _historyActionsComponent
                },

                Loader
                {
                    id: _viewTypeActionsLoader
                    asynchronous: false
                    active: _stackView.depth === 1 && !!root.currentBrowser
                    visible: active

                    sourceComponent: Maui.ToolActions
                    {
                        enabled: !appSettings.globalViewType
                        autoExclusive: true
                        expanded: root.isWide
                        cyclic: true
                        display: ToolButton.IconOnly

                        Action
                        {
                            text: i18n("List")
                            icon.name: "view-list-details"
                            checked: currentBrowser.viewType === FB.FMList.LIST_VIEW
                            checkable: true
                            onTriggered:
                            {
                                if(currentBrowser)
                                {
                                    currentBrowser.setViewType(FB.FMList.LIST_VIEW)
                                }
                            }
                        }

                        Action
                        {
                            text: i18n("Grid")
                            icon.name: "view-list-icons"
                            checked:  currentBrowser.viewType === FB.FMList.ICON_VIEW
                            checkable: true

                            onTriggered:
                            {
                                if(currentBrowser)
                                {
                                    currentBrowser.setViewType(FB.FMList.ICON_VIEW)
                                }
                            }
                        }

                        Action
                        {
                            text: i18n("Miller Columns")
                            icon.name: "view-split-miller-column"
                            checked: currentBrowser.viewType === FB.FMList.MILLER_VIEW
                            checkable: true
                            enabled: FB.FMList.MILLER_VIEW !== undefined

                            onTriggered:
                            {
                                if(currentBrowser && FB.FMList.MILLER_VIEW !== undefined)
                                    currentBrowser.setViewType(FB.FMList.MILLER_VIEW)
                            }
                        }
                    }
                },

                ToolSeparator
                {
                    visible: !_pageLayout.split && _viewTypeActionsLoader.active && _searchToggleLoader.active
                    topPadding: 10
                    bottomPadding: 10
                }
            ]

            rightContent: [

                ToolSeparator
                {
                    visible: !_pageLayout.split && _fileOperationIndicator.visible
                    topPadding: 10
                    bottomPadding: 10
                },

                FB.FileOperationIndicator
                {
                    id: _fileOperationIndicator
                    transferCenter: _fileOperationDialog
                    Maui.Controls.badgeText: _fileOperationIndicator.transferCount > 1 ? String(_fileOperationIndicator.transferCount) : ""

                    contentItem: RowLayout
                    {
                        spacing: Maui.Style.space.small

                        Maui.Icon
                        {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Maui.Style.iconSize
                            Layout.preferredHeight: Maui.Style.iconSize
                            source: _fileOperationIndicator.icon.name
                            color: _fileOperationIndicator.color
                        }
                    }
                },

                ToolSeparator
                {
                    visible: !_pageLayout.split && _viewTypeActionsLoader.active && _networkConnectLoader.active
                    topPadding: 10
                    bottomPadding: 10
                },

                Loader
                {
                    id: _networkConnectLoader
                    asynchronous: true
                    active: _stackView.depth === 1 && !!root.currentSplit && (root.currentSplit.isNetworkView || root.currentSplit.isRemoteConnection || root.currentSplit.isSharedDevice)
                    visible: active

                    sourceComponent: ToolButton
                    {
                        icon.name: (root.currentSplit.isRemoteConnection || root.currentSplit.isSharedDevice) ? "network-disconnect" : "folder-network"
                        ToolTip.visible: hovered
                        ToolTip.text: root.currentSplit.isSharedDevice ? i18n("Disconnect") : root.currentSplit.isRemoteConnection ? i18n("Disconnect from Server") : i18n("Connect to a Server")
                        onClicked: root.currentSplit.isSharedDevice ? sharedStorage.disconnectDevice(sharedFiles.location(root.currentBrowser.currentPath).peer)
                                   : root.currentSplit.isRemoteConnection ? root.openDisconnectDialog() : root.openNetworkDialog()
                    }
                },

                ToolSeparator
                {
                    visible: root.isWide && _viewTypeActionsLoader.active && _searchToggleLoader.active
                    topPadding: 10
                    bottomPadding: 10
                },

                Loader
                {
                    id: _searchToggleLoader
                    asynchronous: true
                    active: root.isWide && _stackView.depth === 1 && !!root.currentBrowser
                    visible: active

                    sourceComponent: ToolButton
                    {
                        icon.name: "edit-find"
                        checked: currentBrowser.settings.searchBarVisible
                        checkable: true
                        onClicked: currentBrowser.toggleSearchBar()
                    }
                },

                ToolSeparator
                {
                    visible: root.isWide && _searchToggleLoader.active && _mainMenuLoader.active
                    topPadding: 10
                    bottomPadding: 10
                    Layout.preferredWidth: visible ? implicitWidth : 0
                },

                Loader
                {
                    asynchronous: true
                    active: !root.isWide && _browserView.browserList.count > 1
                    visible: active
                    sourceComponent: _tabOverviewButtonComponent
                },

                ToolSeparator
                {
                    visible: !root.isWide && _browserView.browserList.count > 1
                    topPadding: 10
                    bottomPadding: 10
                },

                Loader
                {
                    id: _mainMenuLoader
                    asynchronous: true
                    active: _stackView.depth === 1 && !!root.currentBrowser
                    visible: active
                    sourceComponent: Maui.ToolButtonMenu
                    {
                        id: _mainMenu
                        icon.name:  "overflow-menu"

                        Menu
                        {
                            icon.name: "view-sort"
                            title: i18n("Sort")
                            Maui.Controls.component: Component
                            {
                                Item
                                {
                                    implicitWidth: 0
                                    implicitHeight: 0
                                    visible: false
                                }
                            }

                            MenuItem
                            {
                                text: i18n("Type")
                                checked: currentBrowser.sortBy === FB.FMList.MIME
                                checkable: true
                                autoExclusive: true
                                onTriggered:
                                {
                                    currentBrowser.sortBy = FB.FMList.MIME
                                }
                            }

                            MenuItem
                            {
                                text: i18n("Date")
                                checked: currentBrowser.sortBy === FB.FMList.DATE
                                checkable: true
                                autoExclusive: true

                                onTriggered:
                                {
                                    currentBrowser.sortBy = FB.FMList.DATE
                                }
                            }

                            MenuItem
                            {
                                text: i18n("Modified")
                                checked: currentBrowser.sortBy === FB.FMList.MODIFIED
                                checkable: true
                                autoExclusive: true

                                onTriggered:
                                {
                                    currentBrowser.sortBy = FB.FMList.MODIFIED
                                }
                            }

                            MenuItem
                            {
                                text: i18n("Size")
                                checked: currentBrowser.sortBy === FB.FMList.SIZE
                                checkable: true
                                autoExclusive: true

                                onTriggered:
                                {
                                    currentBrowser.sortBy = FB.FMList.SIZE
                                }
                            }

                            MenuItem
                            {
                                text: i18n("Name")
                                checked: currentBrowser.sortBy === FB.FMList.LABEL
                                checkable: true
                                autoExclusive: true

                                onTriggered:
                                {
                                    currentBrowser.sortBy = FB.FMList.LABEL
                                }
                            }
                        }

                        MenuItem
                        {
                            visible: !root.isWide
                            height: visible ? implicitHeight : 0
                            text: i18n("Search")
                            icon.name: "edit-find"
                            checkable: true
                            checked: currentBrowser ? currentBrowser.settings.searchBarVisible : false
                            onTriggered: currentBrowser.toggleSearchBar()
                        }

                        MenuSeparator {}

                        MenuItem
                        {
                            text: i18n("Receive with Fling")
                            icon.name: "download"
                            onTriggered: _shareSheet.receiveDirect()
                        }

                        MenuItem
                        {
                            visible: "localSendDialog" in _shareSheet && _shareSheet.registry.localSendAvailable
                            height: visible ? implicitHeight : 0
                            text: i18n("Receive with LocalSend")
                            icon.name: "download"
                            onTriggered: _shareSheet.localSendDialog.start(true)
                        }

                        MenuItem
                        {
                            text: i18n("Shortcuts")
                            icon.name: "configure-shortcuts"
                            onTriggered:
                            {
                                var dialog = _shortcutsDialogComponent.createObject(root)
                                dialog.open()
                            }
                        }

                        MenuItem
                        {
                            text: i18n("Settings")
                            icon.name: "settings-configure"
                            onTriggered: openConfigDialog()
                        }

                        MenuItem
                        {
                            text: i18n("About")
                            icon.name: "documentinfo"
                            onTriggered: Maui.App.aboutDialog()
                        }
                    }
                }
            ]

            Component
            {
                id: _tabOverviewButtonComponent

                ToolButton
                {
                    display: ToolButton.IconOnly
                    onClicked: _browserView.browserList.openOverview()
                    Layout.alignment: Qt.AlignVCenter
                    height: Maui.Style.rowHeight
                    leftPadding: Maui.Style.space.small
                    rightPadding: Maui.Style.space.small
                    topPadding: 0
                    bottomPadding: 0

                    contentItem: RowLayout
                    {
                        spacing: Maui.Style.space.small

                        Maui.Icon
                        {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Maui.Style.iconSizes.small
                            Layout.preferredHeight: Maui.Style.iconSizes.small
                            source: "view-grid"
                            color: Maui.Theme.textColor
                        }

                        ToolButton
                        {
                            Layout.alignment: Qt.AlignVCenter
                            text: _browserView.browserList.count
                            display: ToolButton.TextOnly
                            font.bold: true
                            font.pointSize: Maui.Style.fontSizes.small
                            ToolTip.visible: false
                            onClicked: {}

                            background: Rectangle
                            {
                                color: Maui.Theme.alternateBackgroundColor
                                radius: Maui.Style.radiusV
                            }
                        }
                    }

                    ToolTip.delay: 1000
                    ToolTip.timeout: 5000
                    ToolTip.visible: hovered
                    ToolTip.text: i18n("Show Tabs")
                }
            }

            headBar.middleContent: Loader
            {
                id: _headBarMiddleLoader

                asynchronous: true

                Layout.fillWidth: true
                Layout.minimumWidth: 100
                Layout.maximumWidth: _stackView.depth > 1 ? 500 : -1
                Layout.alignment: Qt.AlignCenter

                sourceComponent: (_stackView.depth > 1 || !root.currentBrowser) ? _overviewSearchComponent
                                 : root.currentBrowser.settings.searchBarVisible ? _toolbarSearchComponent : _pathBarComponent
                onLoaded:
                {
                    if (root.currentBrowser && root.currentBrowser.settings.searchBarVisible)
                        item.forceActiveFocus()
                }
            }

            Component
            {
                id: _pathBarComponent

                Item
                {
                    implicitHeight: _pathBar.implicitHeight
                    readonly property alias pathBar: _pathBar

                    OpacityAnimator on opacity
                    {
                        from: 0
                        to: 1
                        duration: Maui.Style.units.longDuration
                        running: parent.visible
                    }

                    PathBar
                    {
                        id: _pathBar

                        anchors.centerIn: parent
                        width: _pageLayout.split ? parent.width : Math.min(parent.width, implicitWidth)

                        url: currentBrowser.currentPath

                        onPathChanged: (path) => currentBrowser.openFolder(path)

                        onHomeClicked: currentBrowser.openFolder(FB.FM.homePath())
                        onPlaceClicked: (path) => currentBrowser.openFolder(path)

                        onPlaceRightClicked: (path) =>
                                             {
                                                 _pathBarmenu.path = path
                                                 _pathBarmenu.show()
                                             }

                        Maui.ContextualMenu
                        {
                            id: _pathBarmenu
                            property url path

                            MenuItem
                            {
                                text: i18n("Edit Path")
                                icon.name: "document-edit"
                                onTriggered: _pathBar.showEntryBar()
                            }

                            MenuItem
                            {
                                text: i18n("Bookmark")
                                enabled: !safeFolder.contains(_pathBarmenu.path)
                                icon.name: "bookmark-new"
                                onTriggered: currentBrowser.bookmarkFolder([_pathBarmenu.path])
                            }

                            MenuItem
                            {
                                text: i18n("Open in New Tab")
                                icon.name: "tab-new"
                                onTriggered: openTab(_pathBarmenu.path)
                            }

                            MenuItem
                            {
                                visible: root.currentTab.count === 1
                                text: i18n("Open in Split View")
                                icon.name: "view-split-left-right"
                                onTriggered: currentTab.split(_pathBarmenu.path, Qt.Horizontal)
                            }
                        }
                    }
                }
            }

            Component
            {
                id: _toolbarSearchComponent

                Maui.SearchField
                {
                    readonly property var searchField: root.currentBrowser ? root.currentBrowser.searchField : null
                    readonly property bool filtering: !!searchField && searchField.actions.length > 0 && searchField.actions[0].checked
                    placeholderText: searchField ? searchField.placeholderText : i18n("Search")
                    inputMethodHints: searchField ? searchField.inputMethodHints : Qt.ImhNoAutoUppercase
                    text: searchField ? searchField.text : ""
                    actions: searchField ? searchField.actions : []
                    rightContent: ToolButton
                    {
                        visible: !!root.currentBrowser && root.currentBrowser.isSearchView
                        icon.name: "go-previous"
                        onClicked: if (root.currentBrowser) root.currentBrowser.quitSearch()
                    }
                    onTextEdited: if (searchField) searchField.text = text
                    onAccepted:
                    {
                        const query = text
                        if (filtering)
                        {
                            searchField.text = query
                            searchField.accepted()
                        }
                        else if (root.currentBrowser)
                        {
                            root.currentBrowser.search(query)
                        }
                    }
                    onCleared: if (searchField) searchField.clear()
                    Keys.enabled: filtering
                    Keys.onUpPressed: if (root.currentBrowser) root.currentBrowser.currentView.forceActiveFocus()
                }
            }

            Component
            {
                id: _overviewSearchComponent

                Maui.SearchField
                {
                    placeholderText: i18n("Search for files")
                    onAccepted:
                    {
                        currentBrowser.search(text)

                        if(_stackView.depth > 1)
                            _stackView.pop()
                    }
                }
            }

            StackView
            {
                id: _stackView
                anchors.fill: parent
                clip: false
                Keys.enabled: true
                Keys.forwardTo: currentItem
                background: null

                initialItem: BrowserView
                {
                    id: _browserView
                    visible: StackView.status !== StackView.Inactive
                    flickable: currentBrowser.flickable
                }

                Loader
                {
                    id: _homeViewComponent
                    asynchronous: true
                    visible: StackView.status !== StackView.Inactive
                    active: StackView.status !== StackView.Inactive || item

                    sourceComponent: HomeView {}

                    BusyIndicator
                    {
                        running: parent.status === Loader.Loading
                        anchors.centerIn: parent
                    }
                }
            }
        }
    }

    Component.onCompleted:
    {
        settings.sidebarSections = settings.sidebarSectionsToString(settings.sidebarSections)

        if(settings.overviewStart)
        {
            root.openTab(FB.FM.homePath())

            _stackView.push(_homeViewComponent)
            return
        }

        if(initPaths.length)
        {
            for(var path of initPaths)
                root.openTab(path)
            return;
        }

        const tabs = settings.lastSession
        if(settings.restoreSession && tabs.length)
        {
            restoreSession(tabs)
            return
        }

        root.openTab(FB.FM.homePath())
    }

    function restoreBrowserFocus()
    {
        Qt.callLater(() => {
            if (root.currentBrowser)
                root.currentBrowser.forceActiveFocus()
        })
    }

    function toogleSplitView()
    {
        if(currentTab.count === 2)
            currentTab.pop()
        else
            currentTab.split(currentBrowser.currentPath, Qt.Horizontal)
    }

    function openConfigDialog(showSafeFolder = false)
    {
        var dialog = _configDialogComponent.createObject(root, {showSafeFolder: showSafeFolder})
        dialog.open()
    }

    function closeTab(index)
    {
        _browserView.browserList.closeTab(index)
    }

    function openDirs(paths)
    {
        for(var path of paths)
            root.openTab(path)
    }


    function cleanNetworkAddress(address)
    {
        let value = String(address || "").trim()
        const schemeSeparator = value.indexOf("://")
        if (schemeSeparator >= 0)
            value = value.substring(schemeSeparator + 3)

        const credentialsSeparator = value.lastIndexOf("@")
        if (credentialsSeparator >= 0)
            value = value.substring(credentialsSeparator + 1)

        return value
    }

    function addNetworkServer(protocol, address, username)
    {
        const cleanAddress = root.cleanNetworkAddress(address)
        const servers = (appSettings.networkServers || []).slice()
        const existing = servers.findIndex((server) => server.protocol === protocol && root.cleanNetworkAddress(server.address) === cleanAddress)
        const entry = ({protocol: protocol, address: cleanAddress, username: username})

        if (existing >= 0)
            servers[existing] = entry
        else
            servers.push(entry)

        appSettings.networkServers = servers
    }

    function updateNetworkServer(original, updated)
    {
        const oldProtocol = original ? original.protocol : ""
        const oldAddress = original ? root.cleanNetworkAddress(original.address) : ""
        const oldUsername = original ? original.username : ""
        const newAddress = root.cleanNetworkAddress(updated.address)
        const servers = (appSettings.networkServers || []).slice()
        const displaced = servers.find((entry) => {
            const address = root.cleanNetworkAddress(entry.address)
            const isOldEntry = entry.protocol === oldProtocol && address === oldAddress
            return !isOldEntry && entry.protocol === updated.protocol && address === newAddress
        })
        const filteredServers = servers.filter((entry) => {
            const address = root.cleanNetworkAddress(entry.address)
            const isOldEntry = entry.protocol === oldProtocol && address === oldAddress
            const isNewEntry = entry.protocol === updated.protocol && address === newAddress
            return !isOldEntry && !isNewEntry
        })
        filteredServers.push({protocol: updated.protocol, address: newAddress, username: updated.username})
        appSettings.networkServers = filteredServers

        if (displaced && displaced.username)
            Index.NetworkPasswordManager.remove(displaced.protocol, root.cleanNetworkAddress(displaced.address), displaced.username)

        if (original && oldUsername && (oldProtocol !== updated.protocol || oldAddress !== newAddress || oldUsername !== updated.username))
            Index.NetworkPasswordManager.remove(oldProtocol, oldAddress, oldUsername)
    }

    function networkServerUrl(server)
    {
        const address = root.cleanNetworkAddress(server.address)
        return server.protocol + "://" + address
    }

    function openNetworkUrl(url, target = 0)
    {
        Qt.callLater(() => {
            if (target === 1)
                root.openTab(url)
            else if (target === 2)
                inx.openNewWindow(url)
            else
                root.currentBrowser.openFolder(url)
        })
    }

    function openTrackedNetworkServer(server)
    {
        const url = root.networkServerUrl(server)
        root.pendingNetworkServer = ({protocol: server.protocol, address: root.cleanNetworkAddress(server.address), username: server.username || "", rememberPassword: true, path: url})
        root.openNetworkUrl(url)
    }

    function openNetworkServer(server)
    {
        if (!server.username || Index.NetworkPasswordManager.prepareStored(server.protocol, root.cleanNetworkAddress(server.address), server.username))
            root.openTrackedNetworkServer(server)
        else
            root.openNetworkDialog(server, true)
    }

    function openNetworkServerInNewTab(server)
    {
        if (!server.username || Index.NetworkPasswordManager.prepareStored(server.protocol, root.cleanNetworkAddress(server.address), server.username))
            root.openNetworkUrl(root.networkServerUrl(server), 1)
        else
            root.openNetworkDialog(server, true, 1)
    }

    function openNetworkServerInNewWindow(server)
    {
        if (!server.username || Index.NetworkPasswordManager.prepareStored(server.protocol, root.cleanNetworkAddress(server.address), server.username))
            root.openNetworkUrl(root.networkServerUrl(server), 2)
        else
            root.openNetworkDialog(server, true, 2)
    }

    function disconnectNetworkServer(server)
    {
        const dialog = _disconnectDialogComponent.createObject(root, ({'server': server}))
        dialog.open()
    }

    function removeNetworkServer(server)
    {
        const cleanAddress = root.cleanNetworkAddress(server.address)
        const servers = (appSettings.networkServers || []).filter((entry) => entry.protocol !== server.protocol || root.cleanNetworkAddress(entry.address) !== cleanAddress)
        appSettings.networkServers = servers
        if (server.username)
            Index.NetworkPasswordManager.remove(server.protocol, root.cleanNetworkAddress(server.address), server.username)

        if (root.currentBrowser.isRemoteConnection && String(root.currentBrowser.currentPath).includes(server.address))
            root.currentBrowser.openFolder("remote:/")
    }

    function handleNetworkAuthenticationFailure(path)
    {
        const pendingServer = root.pendingNetworkServer
        if (pendingServer && pendingServer.username)
        {
            Index.NetworkPasswordManager.remove(pendingServer.protocol, root.cleanNetworkAddress(pendingServer.address), pendingServer.username)
            root.pendingNetworkServer = null
            root.initialNetworkRefreshBasePath = ""
            _initialNetworkRefreshTimer.stop()
            return
        }

        const currentPath = String(path).replace(/\/+$/, "")
        const server = (appSettings.networkServers || []).find((entry) => {
            const serverPath = root.networkServerUrl(entry).replace(/\/+$/, "")
            return currentPath === serverPath || currentPath.startsWith(serverPath + "/")
        })

        if (server && server.username)
            Index.NetworkPasswordManager.remove(server.protocol, root.cleanNetworkAddress(server.address), server.username)
    }

    function openNetworkDialog(server, credentialsOnly = false, openTarget = 0, editServer = false)
    {
        const dialog = _networkDialogComponent.createObject(root, server ? {
            initialProtocol: server.protocol,
            initialAddress: root.cleanNetworkAddress(server.address),
            initialUsername: server.username,
            credentialsOnly: credentialsOnly,
            openTarget: openTarget,
            editServer: editServer,
            editingServer: server,
            initialRememberPassword: server && server.username
                                      && Index.NetworkPasswordManager.hasCredentials(server.protocol, root.cleanNetworkAddress(server.address), server.username)
        } : {openTarget: openTarget, editServer: editServer})
        dialog.open()
    }

    function openDisconnectDialog()
    {
        const dialog = _disconnectDialogComponent.createObject(root)
        dialog.open()
    }

    function openTab(path, path2 = "")
    {
        if(path)
        {
            if(_stackView.depth === 2)
                _stackView.pop()


            _browserView.browserList.addTab(_browserComponent, {'path': path, 'path2': path2}, false)
        }
    }

    function tagFiles(urls)
    {
        if(urls.length < 1 || Array.from(urls).some(url => safeFolder.contains(url)))
        {
            return
        }

        if(root.tagsDialog)
        {
            root.tagsDialog.composerList.urls = urls
        }else
        {
           root.tagsDialog = _tagsDialogComponent.createObject(root, ({'composerList.urls' : urls}))
        }

        root.tagsDialog.open()
    }

    /**
     * Add the file urls to the selection
     **/
    function openWith(urls)
    {
        if (urls.length === 0 || Array.from(urls).some(url => safeFolder.contains(url)))
            return

        _openWithDialogComponent.createObject(root, {'urls': urls}).open()
    }

    /**
      *
      **/
    function shareFiles(urls)
    {
        if(urls.length <= 0)
        {
            return
        }

        const files = []
        for (const url of urls) {
            const path = String(url)
            files.push(path.startsWith("/") ? sharedFiles.folderUrl(path) : url)
        }
        if (!files.some(url => safeFolder.contains(url)))
            _shareSheet.shareFiles(files)
    }

    function openPreview(url)
    {
        if (String(url).startsWith("shared:/")) {
            currentSplit.previewShared(url)
            return
        }
        if (safeFolder.contains(url) && (safeFolder.locked || safeFolder.locking || safeFolder.mountError))
            return
        var dialog = _previewerComponent.createObject(root)
        dialog.previewer.setData(url)
        dialog.open()
        dialog.forceActiveFocus()
    }

    function restoreSession(tabs)
    {
        for(var i = 0; i < tabs.length; i++ )
        {
            const tab = tabs[i]

            if(tab.length === 2)
            {
                root.openTab(tab[0].path, tab[1].path)
            }else
            {
                root.openTab(tab[0].path)
            }
        }

        currentTabIndex = settings.lastTabIndex
    }

    /**
      * Remove or add a sidebar section
      */
    function toggleSection(section)
    {
        const value = Number(section)
        const sections = appSettings.normalizeSidebarSections(appSettings.sidebarSections)
        const order = appSettings.sidebarSectionOrder()
        const index = sections.indexOf(value)

        if (index >= 0)
        {
            sections.splice(index, 1)
        } else
        {
            let insertAt = sections.length
            const targetOrder = order.indexOf(value)

            for (let i = 0; i < sections.length; ++i)
            {
                if (order.indexOf(sections[i]) > targetOrder)
                {
                    insertAt = i
                    break
                }
            }

            sections.splice(insertAt, 0, value)
        }

        appSettings.sidebarSections = appSettings.sidebarSectionsToString(sections)
    }

    function isUrlOpen(url : string) : bool
    {
        return _browserView.isUrlOpen(url);
    }

    /**
      * Open menu in the menu button position
     */
    function openMainMenu()
    {
        if(_mainMenuLoader.item)
            _mainMenuLoader.item.open()
    }

    /**
      * Open menu in  the cursor position
      */
    function popupMainMenu()
    {
        if(_mainMenuLoader.item)
            _mainMenuLoader.item.popup()
    }

}
