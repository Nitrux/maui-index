
import QtQuick
import QtQuick.Controls
import QtCore

import org.mauikit.controls as Maui
import org.mauikit.filebrowsing as FB

import org.mauikit.archiver as Arc

import ".."

Maui.ContextualMenu
{
    id: control
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    readonly property bool protectedItem: safeFolder.contains(itemUrl)
    readonly property bool canBookmark: !protectedItem && !control.isExec && control.isDir
    readonly property bool hasDirectoryActions: control.isDir
    readonly property url itemUrl: control.item && control.item.path ? control.item.path : ""
    readonly property bool canDownload: !control.isDir && ["smb", "sftp", "ftp", "ftps", "dav", "davs", "fish"].indexOf(String(control.itemUrl).split(":")[0]) >= 0
    readonly property bool canExtract: !protectedItem && String(control.itemUrl).length > 0 && Arc.StaticArchive.isSupported(control.itemUrl)
    readonly property bool showDirectorySection: canBookmark || hasDirectoryActions
    readonly property var selectedUris: control.item && control.item.path ? _browser.filterSelection(targetList ? String(targetList.path) : currentPath, String(control.item.path)) : []

    /**
      *
      */
    property var item : ({})

    /**
      *
      */
    property int index : -1

    /**
      *
      */
    property bool isDir : false

    /**
      *
      */
    property bool isExec : false

    property var pendingAction: null
    property var targetList: null
    property bool explicitItem: false

    function runAfterClose(action)
    {
        control.pendingAction = action
        control.close()
    }

    /**
      *
      */

    MenuItem
    {
        enabled: !control.isExec
        text: i18n("Select")
        icon.name: "edit-select"
        onTriggered:
        {
            _browser.addToSelection(control.item)
            if(Maui.Handy.isTouch)
                _browser.selectionMode = true
        }
    }

    MenuItem
    {
        id: openWithMenuItem
        enabled: !control.isExec && !control.protectedItem
        text: i18n("Open With")
        icon.name: "document-open"

        onTriggered:
        {
            openWith(_browser.filterSelection(currentPath, control.item.path))
        }
    }

    MenuItem
    {
        text: i18n("Share")
        icon.name: "document-share"
        enabled: !control.protectedItem && control.selectedUris.length > 0
        onTriggered: root.shareFiles(control.selectedUris)
    }

    MenuItem
    {
        visible: control.canDownload
        height: visible ? implicitHeight : -control.spacing
        enabled: visible
        text: i18n("Download")
        icon.name: "download"
        onTriggered:
        {
            FB.FM.copy(control.selectedUris, "file://" + StandardPaths.writableLocation(StandardPaths.DownloadLocation))
            control.close()
        }
    }

    MenuItem
    {
        enabled: control.canExtract || control.isDir || !control.isExec
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: control.canExtract ? i18n("Browse Archive") : i18n("Preview and Info")
        icon.name: "view-preview"
        onTriggered:
        {
            openPreview(control.item.path)
        }
    }

    MenuSeparator {}

    MenuItem
    {
        enabled: !control.isExec && !_browser.isSearchView
        text: i18n("Rename")
        icon.name: "edit-rename"
        onTriggered:
        {
            if (control.explicitItem)
                currentBrowser.renameItem([control.item])
            else
                currentBrowser.renameItem()
        }
    }

    MenuSeparator {}

    MenuItem
    {
        enabled: !control.isExec && !control.protectedItem
        text: i18n("Copy")
        icon.name: "edit-copy"
        onTriggered:
        {
            currentBrowser.copy(control.selectedUris)
        }
    }

    MenuItem
    {
        enabled: !control.isExec && !control.protectedItem
        text: i18n("Cut")
        icon.name: "edit-cut"
        onTriggered:
        {
            currentBrowser.cut(control.selectedUris)
        }
    }

    MenuItem
    {
        enabled: currentBrowser && currentBrowser.currentFMList && currentBrowser.currentFMList.clipboardHasContent
        text: i18n("Paste")
        icon.name: "edit-paste"
        onTriggered: _browser.paste()
    }

    MenuItem
    {
        visible: String(control.itemUrl).startsWith("file:///")
        enabled: visible && !safeFolder.locking && !safeFolder.busy && control.selectedUris.length > 0
        text: control.protectedItem ? i18n("Move out of Safe Folder") : i18n("Move to Safe Folder")
        icon.name: control.protectedItem ? "object-unlocked" : "object-locked"
        onTriggered: {
            const urls = Array.from(control.selectedUris)
            const exporting = control.protectedItem
            control.runAfterClose(() => root.moveSafeFiles(urls, exporting))
        }
    }

    MenuItem
    {
        enabled: !control.isExec && !_browser.isSearchView
        text: i18n("Delete")
        icon.name: "edit-delete"
        onTriggered:
        {
            if (control.item && control.item.path)
                currentBrowser.removeSelection(String(control.item.path))
        }
    }

    MenuSeparator
    {
        visible: showDirectorySection || canExtract
        height: visible ? implicitHeight : -control.spacing
    }

    MenuItem
    {
        enabled: canBookmark
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: i18n("Add Bookmark")
        icon.name: "bookmark-new"
        onTriggered:
        {
            _browser.bookmarkFolder([control.item.path])
        }
    }

    MenuSeparator
    {
        visible: hasDirectoryActions && canBookmark
        height: visible ? implicitHeight : -control.spacing
    }

    MenuItem
    {
        enabled: hasDirectoryActions
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: i18n("Open in New Tab")
        icon.name: "tab-new"
        onTriggered: control.runAfterClose(() => root.openTab(control.item.path))
    }

    MenuItem
    {
        enabled: hasDirectoryActions
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: i18n("Open in New Window")
        icon.name: "window-new"
        onTriggered: control.runAfterClose(() => inx.openNewWindow(control.item.path))
    }

    MenuItem
    {
        enabled: hasDirectoryActions && root.currentTab.count === 1
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: i18n("Open in Split View")
        icon.name: "view-split-left-right"
        onTriggered: control.runAfterClose(() => root.currentTab.split(control.item.path, Qt.Horizontal))
    }

    MenuItem
    {
        enabled: canExtract
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        text: i18n("Extract")
        icon.name: "archive-extract"
        onTriggered:
        {
            let props = ({ 'fileUrl': control.item.path,
                             'destination': currentBrowser.currentPath})
            var dialog = _extractDialogComponent.createObject(root, props)
            dialog.open()
        }
    }

    MenuSeparator
    {
        visible: hasDirectoryActions
        height: visible ? implicitHeight : -control.spacing
    }

    ColorsBar
    {
        id: colorBar
        padding: control.padding
        width: parent.width
        enabled: hasDirectoryActions
        visible: enabled
        height: visible ? implicitHeight : -control.spacing
        Binding on folderColor {
            value: control.item && control.item.icon ? String(control.item.icon) : "folder"
            restoreMode: Binding.RestoreBindingOrValue
        }

        onFolderColorPicked: function(color)
        {
            (control.targetList || currentBrowser.currentFMList).setDirIcon(control.index, color)
            control.close()
        }
    }

    onClosed:
    {
        const action = control.pendingAction
        control.pendingAction = null
        control.index = -1
        control.targetList = null
        control.explicitItem = false
        if(action)
            Qt.callLater(action)
    }

    function showFor(index)
    {
        control.targetList = _browser.currentFMList
        control.explicitItem = false
        control.item = control.targetList.get(index)
        if(item.path.startsWith("tags://") || item.path.startsWith("applications://"))
            return

        if(item)
        {
            control.index = index
            control.isDir = item.isdir == true || item.isdir == "true"
            control.isExec = item.executable == true || item.executable == "true"
            control.show()
        }
    }

    function showForItem(item, list)
    {
        if (!item || !list)
            return

        control.item = item
        control.targetList = list
        control.explicitItem = true
        control.index = list.indexOfFile(String(item.path || ""))

        if(item.path.startsWith("tags://") || item.path.startsWith("applications://"))
            return

        control.isDir = item.isdir == true || item.isdir == "true"
        control.isExec = item.executable == true || item.executable == "true"
        control.show()
    }
}
