// Copyright 2018-2020 Camilo Higuita <milo.h@aol.com>
// Copyright 2018-2020 Nitrux Latinoamericana S.C.
//
// SPDX-License-Identifier: GPL-3.0-or-later


import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

import org.mauikit.controls as Maui
import org.mauikit.filebrowsing as FB

import org.maui.index as Index

import "../previewer"
import ".."

Maui.SplitViewItem
{
    id: control

    readonly property alias browser : _browser
    readonly property alias settings : _browser.settings
    readonly property alias title : _browser.title
    readonly property alias emptyTrashAction : _emptyTrashAction
    readonly property bool protectedLocation: safeFolder.contains(currentPath)
    Connections
    {
        target: safeFolder
        function onContentsChanged() {
            if (control.protectedLocation && _browser.currentFMList)
                _browser.currentFMList.refresh()
        }
        function onSourcesRemoved(urls, destination) {
            const list = _browser.currentFMList
            if (!list)
                return
            if (!_browser.isSearchView && String(control.currentPath).replace(/\/$/, "") === String(destination).replace(/\/$/, "")) {
                list.refresh()
                return
            }
            for (const url of urls) {
                const index = list.indexOfFile(url)
                if (index >= 0 && !FB.FM.fileExists(url))
                    list.remove(index)
            }
        }
        function onPrepareLock() {
            if (control.protectedLocation) {
                if (_browser.isSearchView)
                    _browser.cancelSearch()
                itemMenu.close()
                _browser.openFolder(FB.FM.homePath())
            }
            if (_browser.currentFMList)
                _browser.currentFMList.forgetLocation(safeFolder.mountPath)
        }
    }

    readonly property bool supportsTerminal: !protectedLocation && control.currentPath.startsWith("file://")
    readonly property bool isNetworkView: String(control.currentPath).startsWith("remote:")
    readonly property bool isRemoteConnection: ["smb", "sftp", "ftp", "ftps", "dav", "davs", "fish"].indexOf(String(control.currentPath).split(":")[0]) >= 0
    readonly property bool isSharedDevice: String(currentPath).startsWith("shared:/")
    readonly property bool remoteLoading: (control.isRemoteConnection || control.isSharedDevice)
                                      && _browser.currentFMList !== null
                                      && _browser.currentFMList.status.code === FB.PathStatus.LOADING
    readonly property string terminalShaderError: terminalLoader.item ? terminalLoader.item.customShaderError : ""
    readonly property int terminalPanelHeight: _terminalSplitView.visible ? _terminalSplitView.height : 0

    property alias currentPath: _browser.currentPath
    property alias terminalVisible : _dirConf.terminalVisible
    property string remoteEmptyRefreshPath: ""

    function safePath(path)
    {
        return String(path || "").replace(/^([^:]+:\/\/)(?:[^/@]*@)/, "$1")
    }

    Maui.Controls.title : safePath(currentPath)
    Keys.enabled: true
    Keys.forwardTo: _browser

    background: null

    onCurrentPathChanged:
    {
        if (String(control.currentPath) !== control.remoteEmptyRefreshPath)
            control.remoteEmptyRefreshPath = ""
        if (supportsTerminal)
            syncTerminal()
        else if (currentBrowser)
            terminalVisible = false
    }

    FileMenu
    {
        id: itemMenu
    }

    function sharedError(message) {
        root.notify("dialog-error", i18n("Storage Sharing"), message)
    }

    function fetchShared(item, destination) {
        const location = sharedFiles.location(item.path)
        if (!sharedFiles.fetch(location.peer, location.folder, location.path, Number(item.size), destination))
            sharedError(i18n("Cannot save this file. Check the destination and existing files."))
    }

    function previewShared(path) {
        const list = _browser.currentFMList
        const index = list ? list.indexOfFile(String(path)) : -1
        if (index >= 0) {
            const item = list.get(index)
            if (item.isdir === "true")
                _browser.openFolder(item.path)
            else
                fetchShared(item, "")
        }
    }

    Connections
    {
        target: sharedStorage
        function onDevicesChanged() {
            if (!control.isSharedDevice)
                return
            const id = sharedFiles.location(control.currentPath).peer
            if (!sharedStorage.enabled || !sharedStorage.devices.some(device => device.id === id && device.connected))
                _browser.openFolder(FB.FM.homePath())
        }
        function onRequestFinished(id, result) {
            if (!sharedMenu.request || id !== sharedMenu.request)
                return
            sharedMenu.request = 0
            if (result.error)
                control.sharedError(i18n("The remote operation failed. Check access and file names."))
            else if (sharedMenu.targetList)
                sharedMenu.targetList.refresh()
        }
    }

    Connections
    {
        target: sharedFiles
        function onCompleted(device, file, preview) {
            if (!preview && !file.toString() && control.isSharedDevice
                    && sharedFiles.location(control.currentPath).peer === device)
                _browser.currentFMList.refresh()
        }
    }

    Maui.ContextualMenu
    {
        id: sharedMenu
        property var entry: null
        property var targetList
        property var location: ({})
        property int request: 0
        readonly property bool directory: !!entry && entry.isdir === "true"
        readonly property bool writable: !!location.writable
        readonly property bool busy: request !== 0 || sharedFiles.busy

        function showFor(item, list) {
            entry = item
            targetList = list
            location = sharedFiles.location(list.path)
            show()
        }

        function child(name) {
            return location.path ? location.path + "/" + name : name
        }

        function queue(id) {
            request = id
            if (!id)
                control.sharedError(i18n("The device is busy or disconnected."))
        }

        MenuItem
        {
            text: i18n("Open")
            icon.name: "document-open"
            visible: !!sharedMenu.entry
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: sharedMenu.directory ? _browser.openFolder(sharedMenu.entry.path)
                                              : control.fetchShared(sharedMenu.entry, "")
        }
        MenuItem
        {
            text: i18n("Open in New Tab")
            icon.name: "tab-new"
            visible: sharedMenu.directory
            height: visible ? implicitHeight : -sharedMenu.spacing
            onTriggered: root.openTab(sharedMenu.entry.path)
        }
        MenuItem
        {
            text: i18n("Open in Split View")
            icon.name: "view-split-left-right"
            visible: sharedMenu.directory && root.currentTab.count === 1
            height: visible ? implicitHeight : -sharedMenu.spacing
            onTriggered: root.currentTab.split(sharedMenu.entry.path, Qt.Horizontal)
        }
        MenuItem
        {
            text: i18n("Download")
            icon.name: "download"
            visible: !!sharedMenu.entry && !sharedMenu.directory
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: {
                const item = sharedMenu.entry
                const selection = _browser.selectionBar
                const files = selection && selection.contains(item.path)
                    ? Array.from(selection.items).filter(file => String(file.path).startsWith("shared:/") && file.isdir !== "true")
                    : [item]
                sharedPicker.createObject(control, {files: files}).open()
            }
        }
        MenuItem
        {
            text: sharedMenu.entry ? i18n("Rename") : i18n("New Folder")
            icon.name: sharedMenu.entry ? "edit-rename" : "folder-new"
            visible: sharedMenu.writable
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: sharedName.createObject(control, {original: sharedMenu.entry ? sharedMenu.entry.label : ""}).open()
        }
        MenuItem
        {
            text: i18n("Delete")
            icon.name: "edit-delete"
            visible: !!sharedMenu.entry && sharedMenu.writable
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: sharedDeletion.createObject(control, {name: sharedMenu.entry.label}).open()
        }
        MenuItem
        {
            text: i18n("Upload File")
            icon.name: "go-up"
            visible: !sharedMenu.entry && sharedMenu.writable
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: sharedPicker.createObject(control, {files: null}).open()
        }
        MenuItem
        {
            text: i18n("Refresh")
            icon.name: "view-refresh"
            visible: !sharedMenu.entry
            height: visible ? implicitHeight : -sharedMenu.spacing
            enabled: !sharedMenu.busy
            onTriggered: sharedMenu.targetList.refresh()
        }
        MenuItem
        {
            text: i18n("Disconnect")
            icon.name: "network-disconnect"
            visible: !sharedMenu.entry
            height: visible ? implicitHeight : -sharedMenu.spacing
            onTriggered: sharedStorage.disconnectDevice(sharedMenu.location.peer)
        }
    }

    Component
    {
        id: sharedPicker
        FB.FileDialog
        {
            required property var files
            singleSelection: true
            browser.settings.onlyDirs: !!files
            onUrlsSelected: urls => {
                const location = sharedMenu.location
                if (files) {
                    if (!sharedFiles.download(files, urls[0]))
                        control.sharedError(i18n("Cannot save this file. Check the destination and existing files."))
                } else if (!sharedFiles.upload(location.peer, location.folder, location.path, urls[0]))
                    control.sharedError(i18n("Choose a local file to upload."))
            }
            onClosed: destroy()
        }
    }

    Component
    {
        id: sharedName
        Maui.InputDialog
        {
            required property string original
            title: original ? i18n("Rename") : i18n("New Folder")
            textEntry.text: original
            onFinished: value => {
                if (!value || value.includes("/") || value === "." || value === "..") {
                    control.sharedError(i18n("Enter a valid name."))
                    return
                }
                const location = sharedMenu.location
                const path = sharedMenu.child(value)
                sharedMenu.queue(original ? sharedStorage.rename(location.peer, location.folder, sharedMenu.child(original), path)
                                          : sharedStorage.makeDirectory(location.peer, location.folder, path))
            }
            onClosed: destroy()
        }
    }

    Component
    {
        id: sharedDeletion
        Maui.InfoDialog
        {
            required property string name
            title: i18n("Delete Remote Item")
            message: i18n("Permanently delete %1 from the other device?", name)
            template.label2.textFormat: Text.PlainText
            standardButtons: Dialog.Yes | Dialog.No
            onAccepted: {
                const location = sharedMenu.location
                sharedMenu.queue(sharedStorage.remove(location.peer, location.folder, sharedMenu.child(name)))
                close()
            }
            onRejected: close()
            onClosed: destroy()
        }
    }

    Maui.ContextualMenu
    {
        id: _trashItemMenu
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        property var targetList: null
        property var urls: []

        MenuItem
        {
            text: i18n("Restore")
            icon.name: "edit-undo"
            enabled: !_browser.readOnly && _trashItemMenu.targetList && !_trashItemMenu.targetList.readOnly
                && _trashItemMenu.urls.length > 0
                && _trashItemMenu.urls.every(url => /^trash:\/+[^/]+\/?$/.test(String(url)))
            onTriggered: _trashItemMenu.targetList.restoreFromTrash(Array.from(_trashItemMenu.urls))
        }

        function showForItem(item, list)
        {
            targetList = list
            urls = _browser.filterSelection(String(list.path), String(item.path))
            show()
        }
    }

    Component
    {
        id: _millerPreviewComponent
        MillerPreview
        {
        }
    }

    Maui.ContextualMenu
    {
        id: _tagMenu
        property string tag

        MenuItem
        {
            text: i18n("Edit")
            icon.name: "document-edit"
            onTriggered:
            {}
        }

        MenuItem
        {
            text: i18n("Remove")
            icon.name: "edit-delete"
            onTriggered:
            {
                var dialog = _removeTagDialogComponent.createObject(root, ({'tag' : _tagMenu.tag}))
                dialog.open()
            }
        }
    }

    Maui.ContextualMenu
    {
        id: _emptyAreaMenu
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        readonly property bool hasClipboardContent: !_browser.readOnly && _browser.currentFMList && _browser.currentFMList.clipboardHasContent

        MenuItem
        {
            id: _pasteMenuItem
            visible: _emptyAreaMenu.hasClipboardContent
            enabled: _emptyAreaMenu.hasClipboardContent
            height: _emptyAreaMenu.hasClipboardContent ? implicitHeight : -_emptyAreaMenu.spacing
            text: i18n("Paste")
            icon.name: "edit-paste"
            onTriggered: _browser.paste()
        }

        MenuSeparator
        {
            visible: _emptyAreaMenu.hasClipboardContent
            height: _emptyAreaMenu.hasClipboardContent ? implicitHeight : -_emptyAreaMenu.spacing
        }

        MenuItem
        {
            text: i18n("New Item")
            icon.name: "folder-new"
            onTriggered: _browser.newItem()
        }

        MenuItem
        {
            visible: supportsTerminal && !Maui.Handy.isMobile
            enabled: supportsTerminal && !Maui.Handy.isMobile
            height: visible ? implicitHeight : -_emptyAreaMenu.spacing
            text: i18n("Open Terminal Here")
            icon.name: "dialog-scripts"
            onTriggered: inx.openTerminal(_browser.currentPath, appSettings.terminalExecutable)
        }

        MenuItem
        {
            text: i18n("Select All")
            icon.name: "edit-select-all"
            onTriggered: _browser.selectAll()
        }
    }

    Component
    {
        id: _removeTagDialogComponent
        Maui.InfoDialog
        {
            id: _removeTagDialog
            padding: 0
            spacing: Maui.Style.space.small
            width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
            height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
            Binding
            {
                target: _removeTagDialog.contentItem
                property: "rightPadding"
                value: Maui.Style.contentMargins + _removeTagDialog.contentItem.effectiveScrollBarWidth
            }
            Binding
            {
                target: _removeTagDialog.footer
                property: "padding"
                value: Maui.Style.contentMargins
            }
            property string tag

            title: i18n("Remove '%1'", tag)
            standardButtons: Dialog.Discard | Dialog.Cancel
            Component.onCompleted: standardButton(Dialog.Discard).text = i18n("Remove")

            message: i18n("Are you sure you want to remove this tag? This operation can not be undone.")
            onClosed:
            {
                control.restoreBrowserFocus()
                destroy()
            }
            onDiscarded:
            {
                FB.Tagging.removeTag(tag, false)
                close()
            }

            onRejected: close()
        }
    }

    Action
    {
        id: _emptyTrashAction
        text: i18n("Empty Trash")
        icon.name: "trash-empty"
        Maui.Controls.status: Maui.Controls.Negative
        enabled: _browser.currentFMList && _browser.currentFMList.count > 0
        onTriggered:
        {
            const job = FB.FM.emptyTrash()
            if(job && _browser.currentFMList)
            {
                job.finished.connect(() => _browser.currentFMList.clearContents())
            }
        }
    }

    Maui.SplitView
    {
        anchors.fill: parent
        anchors.bottomMargin: !selectionBar.hidden && (terminalVisible) ? selectionBar.height : 0
        spacing: 0
        orientation: Qt.Vertical
        background: null

        layer.enabled: GraphicsInfo.api !== GraphicsInfo.Software
                       && control.SplitView.view.count > 1
                       && control.SplitView.view.currentIndex !== control.splitIndex
        layer.effect: MultiEffect
        {
            saturation: -1
        }

        FB.FileBrowser
        {
            id: _browser
            readOnly: control.isSharedDevice
            title: /^shared:\/[^/]+$/.test(currentPath)
                ? (sharedStorage.devices.find(device => device.id === sharedFiles.location(currentPath).peer)?.name || view.title)
                : view.title

            SplitView.fillWidth: true
            SplitView.fillHeight: true
            Maui.Theme.colorSet: Maui.Theme.View
            background: null
            footBar.visible: false
            headBar.visible: false

            property int viewType: appSettings.globalViewType ? appSettings.viewType : _dirConf.viewType
            property alias sortBy : _dirConf.sortKey

            function setViewType(value)
            {
                if (appSettings.globalViewType)
                {
                    appSettings.viewType = value
                    return
                }

                _dirConf.viewType = value
            }

            headerContainer.margins: appSettings.floatyUI ? Maui.Style.contentMargins : 0
            headerContainer.topMargin: 0

            altHeader: _browserView.altHeader
            selectionBar: root.selectionBar
            gridItemSize: switch(appSettings.gridSize)
                          {
                          case 0: return 78;
                          case 1: return 96;
                          case 2: return 126;
                          case 3: return 166;
                          case 4: return 216;
                          default: return 126;
                          }

            listItemSize:   switch(appSettings.listSize)
                            {
                            case 0: return 32;
                            case 1: return 48;
                            case 2: return 64;
                            case 3: return 96;
                            case 4: return 120;
                            default: return 96;
                            }

            selectionMode: root.selectionMode
            deleteToTrash: !control.protectedLocation && appSettings.deleteToTrash
            onSelectionModeChanged:
            {
                root.selectionMode = selectionMode
                selectionMode = Qt.binding(function() { return root.selectionMode })
            } // rebind this property in case filebrowser breaks it

            settings.showHiddenFiles: appSettings.showHiddenFiles
            settings.showThumbnails: !control.protectedLocation && appSettings.showThumbnails
            settings.foldersFirst: sortSettings.foldersFirst
            settings.group: sortSettings.group

            settings.sortBy:  _dirConf.sortKey
            settings.viewType: _browser.viewType

            audioFallbackImageSource: (settings.viewType === FB.FMList.LIST_VIEW || settings.viewType === FB.FMList.MILLER_VIEW) ? "qrc:/assets/cover_32x32.svg" : "qrc:/assets/cover_64x64.svg"

            moveHandler: (urls, destination) => {
                const inside = safeFolder.contains(destination)
                if (!Array.from(urls).some(url => safeFolder.contains(url) !== inside))
                    return false
                const sources = Array.from(urls)
                root.accessSafeFolder(() => safeFolder.transfer(sources, destination))
                return true
            }
            fileOpenHandler: path => {
                if (String(path).startsWith("shared:/"))
                    control.previewShared(path)
                else if (safeFolder.contains(path))
                    root.openPreview(path)
                else
                    FB.FM.openUrl(path)
            }
            onFileRequested: (path) => openPreview(path)

            Index.FolderConfig
            {
                id:  _dirConf
                path: control.currentPath
                enabled: !control.protectedLocation && appSettings.dirConf
                fallbackSortKey: sortSettings.sortBy
                fallbackViewType: appSettings.viewType
            }

            browser.holder.actions: []
            browser.holder.visible: control.remoteLoading ? true : control.isNetworkView ? false : (browser.currentFMList.status.code === FB.PathStatus.ERROR || (browser.currentFMList.status.code === FB.PathStatus.READY && browser.currentFMList.status.empty) && browser.currentFMList.count <= 0)
            browser.holder.emoji: control.remoteLoading ? "folder-network" : control.isNetworkView ? "folder-network" : browser.currentFMList.status.icon
            browser.holder.title: control.remoteLoading ? i18n("Loading server contents…") : control.isNetworkView ? i18n("No server connected") : browser.currentFMList.status.title
            browser.holder.body: control.remoteLoading ? i18n("Retrieving the server contents.") : control.isNetworkView ? i18n("Use the Connect to a server button to browse a network location.") : browser.currentFMList.status.message

            Maui.ContextualMenu
            {
                id: _networkServerMenu
                property var server: null
                onClosed: server = null

                MenuItem
                {
                    text: i18n("Open in New Tab")
                    icon.name: "tab-new"
                    onTriggered: root.openNetworkServerInNewTab(_networkServerMenu.server)
                }

                MenuItem
                {
                    text: i18n("Open in New Window")
                    icon.name: "window-new"
                    onTriggered: root.openNetworkServerInNewWindow(_networkServerMenu.server)
                }

                MenuSeparator {}

                MenuItem
                {
                    text: i18n("Remove Server")
                    icon.name: "network-disconnect"
                    onTriggered: root.disconnectNetworkServer(_networkServerMenu.server)
                }
            }

            Loader
            {
                id: _networkServerGridLoader
                anchors.fill: parent
                z: 1
                active: control.isNetworkView
                        && appSettings.networkServers.length > 0
                        && _browser.settings.viewType === FB.FMList.ICON_VIEW
                visible: active


                sourceComponent: Maui.GridBrowser
                {
                    anchors.fill: parent
                    itemSize: _browser.gridItemSize
                    adaptContent: false
                    model: appSettings.networkServers
                    Keys.enabled: true
                    Keys.onPressed: (event) =>
                    {
                        if (event.key === Qt.Key_T && (event.modifiers & Qt.ControlModifier))
                        {
                            root.openTab(control.currentPath)
                            event.accepted = true
                        }
                    }


                    delegate: FB.NetworkServerDelegate
                    {
                        width: GridView.view.cellWidth
                        height: GridView.view.cellHeight
                        gridItemSize: GridView.view.itemSize
                        serverAddress: root.cleanNetworkAddress(modelData.address)
                        serverProtocol: String(modelData.protocol).toUpperCase()
                        onClicked: root.openNetworkServer(modelData)
                        onRightClicked:
                        {
                            _networkServerMenu.server = modelData
                            _networkServerMenu.show()
                        }
                    }
                }
            }


            Loader
            {
                id: _networkServerListLoader
                anchors.fill: parent
                z: 1
                active: control.isNetworkView
                        && appSettings.networkServers.length > 0
                        && _browser.settings.viewType !== FB.FMList.ICON_VIEW
                visible: active

                sourceComponent: Maui.ListBrowser
                {
                    anchors.fill: parent
                    model: appSettings.networkServers

                    delegate: Maui.ListDelegate
                    {
                        width: ListView.view.width
                        iconName: "folder-network"
                        label: root.cleanNetworkAddress(modelData.address)
                        label2: String(modelData.protocol).toUpperCase()
                        tooltipText: root.cleanNetworkAddress(modelData.address)

                        onClicked: root.openNetworkServer(modelData)
                        onRightClicked:
                        {
                            _networkServerMenu.server = modelData
                            _networkServerMenu.show()
                        }
                    }
                }
            }


            Connections
            {
                target: _browser.dropArea
                ignoreUnknownSignals: true
                function onEntered()
                {
                    control.focusSplitItem()
                }
            }

            onKeyPress: (event) =>
                        {
                            if (event.key === Qt.Key_Forward)
                            {
                                _browser.goForward()
                                event.accepted = true
                                return
                            }

                            if((event.key === Qt.Key_T) && (event.modifiers & Qt.ControlModifier))
                            {
                                openTab(control.currentPath)
                                event.accepted = true
                                return
                            }

                            // Shortcut for closing tab
                            if((event.key === Qt.Key_W) && (event.modifiers & Qt.ControlModifier))
                            {
                                if(_browserView.browserList.count > 1)
                                root.closeTab(_browserView.currentTabIndex)
                                event.accepted = true
                                return
                            }

                            if((event.key === Qt.Key_K) && (event.modifiers & Qt.ControlModifier))
                            {
                                pathBar.pathBar.showEntryBar()
                                event.accepted = true
                                return
                            }

                            if(event.key === Qt.Key_F4)
                            {
                                if (supportsTerminal)
                                {
                                    toogleTerminal()
                                    event.accepted = true
                                }
                                return
                            }

                            if(event.key === Qt.Key_F3)
                            {
                                toogleSplitView()
                                event.accepted = true
                                return
                            }

                            if((event.key === Qt.Key_N) && (event.modifiers & Qt.ControlModifier))
                            {
                                newItem()
                                event.accepted = true
                                return
                            }

                            if((event.key === Qt.Key_H) && (event.modifiers & Qt.ControlModifier))
                            {
                                appSettings.showHiddenFiles = !appSettings.showHiddenFiles
                                event.accepted = true
                                return
                            }

                            if(event.key === Qt.Key_Space)
                            {
                                if(_browser.viewType !== FB.FMList.MILLER_VIEW
                                        && _browser.currentIndex > -1
                                        && _browser.currentView.count > 0)
                                {
                                    openPreview(_browser.currentFMModel.get(_browser.currentIndex).path)
                                }
                                event.accepted = true
                                return
                            }
                        }

            onItemClicked: (index) =>
                           {
                               if (_browser.viewType === FB.FMList.MILLER_VIEW)
                                   return

                               const item = currentFMModel.get(index)

                               //                handleSelectionState(item)

                               if(Maui.Handy.singleClick)
                               {
                                   if(appSettings.previewFiles && item.isdir != "true" && !root.selectionMode)
                                   {
                                       openPreview(item.path)
                                   }else
                                   {
                                       openItem(index)
                                   }
                               }
                           }

            onItemDoubleClicked: (index) =>
                                 {
                                     if (_browser.viewType === FB.FMList.MILLER_VIEW)
                                         return

                                     const item = currentFMModel.get(index)
                                     //                handleSelectionState(item)

                                     if(!Maui.Handy.singleClick)
                                     {
                                         if(appSettings.previewFiles && item.isdir != "true" && !root.selectionMode)
                                         {
                                             openPreview(item.path)
                                         }else
                                         {
                                             openItem(index)
                                         }
                                     }
                                 }

            onItemRightClicked: (index) =>
                                {
                                    const itemIndex = _browser.currentFMModel.mappedToSource(index)
                                    const item = _browser.currentFMModel.get(index)
                                    //                handleSelectionState(item)

                                    if (control.isSharedDevice) {
                                        sharedMenu.showFor(item, _browser.currentFMList)
                                        return
                                    }

                                    if(item.path.startsWith("tags://"))
                                    {
                                        _tagMenu.tag = item.label
                                        _tagMenu.show()
                                    }

                                    if(_browser.currentFMList.pathType === FB.FMList.TRASH_PATH)
                                    {
                                        _trashItemMenu.showForItem(item, _browser.currentFMList)
                                    }
                                    else
                                    {
                                        itemMenu.showFor(itemIndex)
                                    }
                                }

            Connections
            {
                target: _browser
                ignoreUnknownSignals: true

                function onMillerItemRightClicked(item, list)
                {
                    if (String(item.path).startsWith("shared:/"))
                        sharedMenu.showFor(item, list)
                    else if(String(item.path || "").startsWith("tags://"))
                    {
                        _tagMenu.tag = item.label
                        _tagMenu.show()
                    }
                    else if(list.pathType === FB.FMList.TRASH_PATH)
                    {
                        _trashItemMenu.showForItem(item, list)
                    }
                    else
                    {
                        itemMenu.showForItem(item, list)
                    }
                }
            }

            onRightClicked:
            {
                if (control.isSharedDevice)
                    sharedMenu.showFor(null, _browser.currentFMList)
                else
                    _emptyAreaMenu.show()
            }
        }

        Maui.SplitViewItem
        {
            id: _terminalSplitView
            SplitView.fillWidth: true
            SplitView.preferredHeight: 200
            SplitView.maximumHeight: parent.height * 0.5
            SplitView.minimumHeight : 100
            autoClose: false
            visible: control.terminalVisible || _terminalTransition.running
            clip: true
            focus: false
            focusPolicy: Qt.NoFocus
            background: null

            states: State
            {
                name: "collapsed"
                when: !control.terminalVisible

                PropertyChanges
                {
                    target: _terminalSplitView
                    SplitView.preferredHeight: 0
                    SplitView.minimumHeight: 0
                    SplitView.maximumHeight: 0
                }
            }

            transitions: Transition
            {
                id: _terminalTransition
                enabled: false

                NumberAnimation
                {
                    target: _terminalSplitView.SplitView
                    properties: "preferredHeight,minimumHeight,maximumHeight"
                    duration: Maui.Style.units.longDuration
                    easing.type: Easing.InOutCubic
                }
            }

            Loader
            {
                id: terminalLoader
                readonly property string workingDirectory: control.supportsTerminal ? sharedFiles.localPath(control.currentPath) : ""
                Maui.Controls.title: i18n("Terminal")
                anchors.fill: parent
                visible: active
                asynchronous: true
                active: terminalVisible || item
                focus: false
                onLoaded:
                {
                    control.forceActiveFocus()
                    syncTerminal()
                }
            }

        }
    }

    Maui.ProgressIndicator
    {
        id: _remoteLoadingProgress
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        z: 20
        visible: control.remoteLoading
    }

    Loader
    {
        id: _networkPlaceholderLoader
        anchors.fill: parent
        z: 10
        active: control.isNetworkView && appSettings.networkServers.length === 0
        visible: active


        sourceComponent: Maui.Holder
        {
            anchors.fill: parent
            emoji: "folder-network"
            title: i18n("No server connected")
            body: i18n("Use the Connect to a server button to browse a network location.")
        }
    }

    Connections
    {
        target: _browser.currentFMList
        function onStatusChanged()
        {
            const path = String(control.currentPath)
            if (!control.isRemoteConnection
                    || (target.status.code !== FB.PathStatus.READY && target.status.code !== FB.PathStatus.ERROR)
                    || target.count > 0
                    || control.remoteEmptyRefreshPath === path)
                return

            control.remoteEmptyRefreshPath = path
            Qt.callLater(() => {
                target.refresh()
            })
        }

    }

    Component.onCompleted:
    {
        _browser.millerPreviewComponent = Qt.binding(() => control.protectedLocation ? null : _millerPreviewComponent)

        //set these values in here to avoid global binding them, so each view can have different sorting settings
        settings.foldersFirst = sortSettings.foldersFirst
        settings.group = sortSettings.group

        terminalLoader.setSource("Terminal.qml")
        control.forceActiveFocus()
        _terminalTransition.enabled = true
    }

    function syncTerminal()
    {
        const path = control.currentPath
        if (supportsTerminal && !safeFolder.contains(path) && terminalLoader.item && appSettings.syncTerminal && FB.FM.fileExists(path))
            terminalLoader.item.session.changeDir(sharedFiles.localPath(path))
    }

    function handleSelectionState(item)
    {
        if((selectionBar.count > 0) && (!Maui.Handy.isMobile) && (!item || !selectionBar.contains(item.url)))
        {
            selectionBar.clear()
        }
    }

    function toogleTerminal()
    {
        if (!supportsTerminal)
            return

        terminalVisible = !terminalVisible

        if (terminalVisible)
        {
            if (terminalLoader.item)
            {
                syncTerminal()
                terminalLoader.item.forceActiveFocus()
            }
        }
        else
        {
            control.forceActiveFocus()
        }
    }

    function restoreBrowserFocus()
    {
        Qt.callLater(() => control.forceActiveFocus())
    }

    function forceActiveFocus()
    {
        browser.forceActiveFocus()
    }
}
