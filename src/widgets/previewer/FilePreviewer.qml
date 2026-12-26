import QtQuick
import QtQuick.Layouts

import org.mauikit.controls as Maui

import org.mauikit.filebrowsing as FB
import org.mauikit.archiver as Arc
import org.maui.index as Index

Item
{
    id: control
    focus: !control.compact
    implicitHeight: previewLayout.implicitHeight
    property url currentUrl: ""
    readonly property bool protectedFile: safeFolder.contains(currentUrl)
    property bool compact: false
    property url previewHandle: ""
    readonly property url contentUrl: protectedFile ? previewHandle : currentUrl
    function releaseHandle() {
        if (String(previewHandle).length) {
            safeFolder.releasePreview(previewHandle)
            previewHandle = ""
        }
    }
    Component.onDestruction: releaseHandle()

    ListModel { id: infoModel }
    readonly property string title : String(iteminfo.label || "")
    property var iteminfo : ({})

    property bool isDir : false

    onVisibleChanged:
    {
        if (!visible)
        {
            previewLoader.source = ""
            directoryInfo.url = ""
        }
        else if (Object.keys(iteminfo).length > 0)
        {
            directoryInfo.url = control.isDir && !control.protectedFile ? control.currentUrl : ""
            control.show()
        }
    }

    onCurrentUrlChanged:
    {
        previewLoader.source = ""
        releaseHandle()
        directoryInfo.url = ""
        infoModel.clear()
        isDir = false
    }

    Index.FilePreviewProvider
    {
        url: control.visible ? control.currentUrl : ""
        onInfoChanged:
        {
            control.iteminfo = info
            if (Object.keys(info).length === 0)
                return

            const thumbnail = String(info.thumbnail || "")
            if (thumbnail.startsWith("image://thumbnailer/"))
                control.iteminfo.thumbnail = "image://thumbnailer/priority/" + thumbnail.slice("image://thumbnailer/".length)

            const resolvedMime = String(info.mime || "")
            if (!String(info.thumbnail || "").length
                    && (FB.FM.checkFileType(FB.FMList.VIDEO, resolvedMime)
                        || FB.FM.checkFileType(FB.FMList.AUDIO, resolvedMime)))
                control.iteminfo.thumbnail = "image://thumbnailer/priority/" + control.currentUrl

            if (control.protectedFile)
                control.iteminfo.thumbnail = ""

            control.isDir = info.isdir === true || info.isdir === "true"
            directoryInfo.url = control.isDir && !control.protectedFile ? control.currentUrl : ""
            control.initModel()
            control.show()
        }
    }

    Index.DirInfo
    {
        id: directoryInfo
        onSizeChanged: control.updateDirectorySize()
    }

    ColumnLayout
    {
        id: previewLayout
        anchors.fill: parent

        spacing: Maui.Style.space.medium

        Loader
        {
            id: previewLoader
            Layout.fillWidth: true
            Layout.preferredHeight: Maui.Style.units.gridUnit * (control.compact ? 18 : 24)
            clip: true
            Layout.topMargin: control.isDir ? Maui.Style.space.large : 0
            asynchronous: true
        }

        FB.TagsBar
        {
            Layout.fillWidth: true
            visible: !control.compact && count > 0
            allowEditMode: true
            list.urls: control.protectedFile ? [] : [control.currentUrl]
            list.strict: false

            onTagRemovedClicked: (index) => list.removeFromUrls(index)
            onTagsEdited: (tags) => list.updateToUrls(tags)
        }

        Rectangle
        {
            id: detailsCard
            Layout.fillWidth: true
            visible: !control.compact && !control.protectedFile
            Layout.topMargin: Maui.Style.space.medium
            color: Maui.Theme.alternateBackgroundColor
            radius: Maui.Style.radiusV
            border.color: Maui.Theme.backgroundColor
            border.width: 1
            implicitHeight: detailsLayout.implicitHeight + Maui.Style.contentMargins * 2

            ColumnLayout
            {
                id: detailsLayout
                anchors.fill: parent
                anchors.margins: Maui.Style.contentMargins
                spacing: Maui.Style.space.small

                Maui.SectionHeader
                {
                    Layout.fillWidth: true
                    text1: i18n("Details")
                    text2: i18n("File information")
                    label2.wrapMode: Text.Wrap
                }

                Flow
                {
                    Layout.fillWidth: true
                    spacing: Maui.Style.space.small

                    Repeater
                    {
                        model: infoModel
                        delegate: Maui.FlexSectionItem
                        {
                            Layout.fillWidth: true
                            width: model.key === i18n("Path") || model.key === i18n("Symbolic Link")
                                   ? parent.width
                                   : Math.min(implicitWidth, parent.width / 2)
                            visible: model.value && String(model.value).length > 0
                            flat: true
                            label1.text: model.key
                            label2.text: model.value
                            label2.wrapMode: Text.Wrap
                            label2.elide: Text.ElideNone
                        }
                    }
                }
            }
        }

        FileProperties
        {
            Layout.fillWidth: true
            visible: !control.compact && !control.protectedFile
            Layout.alignment: Qt.AlignCenter
            url: control.protectedFile ? "" : control.currentUrl
            spacing: parent.spacing
        }
    }

    function show()
    {
        if (!control.visible)
            return
        control.isDir = iteminfo.isdir === true || iteminfo.isdir === "true"

        var source = "DefaultPreview.qml"
        if(FB.FM.checkFileType(FB.FMList.AUDIO, iteminfo.mime))
        {
            source = "AudioPreview.qml"
        }else if(FB.FM.checkFileType(FB.FMList.VIDEO, iteminfo.mime))
        {
            source = "VideoPreview.qml"
        }else if(FB.FM.checkFileType(FB.FMList.TEXT, iteminfo.mime))
        {
            source = "TextPreview.qml"
        }else if(FB.FM.checkFileType(FB.FMList.IMAGE, iteminfo.mime))
        {
            source = "ImagePreview.qml"
        }else if(FB.FM.checkFileType(FB.FMList.DOCUMENT, iteminfo.mime))
        {
            source = "DocumentPreview.qml"
        }else if(!control.protectedFile && Arc.StaticArchive.isSupported(iteminfo.path))
        {
            source = "CompressedPreview.qml"
        }else if(FB.FM.checkFileType(FB.FMList.FONT, iteminfo.mime))
        {
            source = "FontPreviewer.qml"
        }else
        {
            source = "DefaultPreview.qml"
        }

        if (control.protectedFile && source !== "DefaultPreview.qml" && !String(control.previewHandle).length) {
            control.previewHandle = safeFolder.preview(control.currentUrl)
            if (!String(control.previewHandle).length)
                source = "DefaultPreview.qml"
        }

        if (previewLoader.source == source)
            previewLoader.source = ""

        previewLoader.source = source
    }

    function initModel()
    {
        infoModel.clear()
        // infoModel.append({key: "Name", value: iteminfo.label})
        infoModel.append({key: i18n("Type"), value: iteminfo.mime})
        infoModel.append({key: i18n("Date"), value: Qt.formatDateTime(new Date(iteminfo.date), "d MMM yyyy")})
        infoModel.append({key: i18n("Modified"), value: Qt.formatDateTime(new Date(iteminfo.modified), "d MMM yyyy")})
        infoModel.append({key: i18n("Last Read"), value: Qt.formatDateTime(new Date(iteminfo.lastread), "d MMM yyyy")})
        infoModel.append({key: i18n("Owner"), value: String(iteminfo.owner || "")})
        infoModel.append({key: i18n("Group"), value: String(iteminfo.group || "")})
        infoModel.append({key: control.isDir ? i18n("Contents Size") : i18n("Size"), value: control.isDir ? "" : Maui.Handy.formatSize(iteminfo.size)})
        infoModel.append({key: i18n("Symbolic Link"), value: displayPath(iteminfo.symlink)})
        infoModel.append({key: i18n("Path"), value: displayPath(iteminfo.path)})
        // infoModel.append({key: "Thumbnail", value: iteminfo.thumbnail})
        // infoModel.append({key: "Icon Name", value: iteminfo.icon})
    }

    function updateDirectorySize()
    {
        if (!control.isDir)
            return

        for (var i = 0; i < infoModel.count; ++i)
        {
            if (infoModel.get(i).key !== i18n("Contents Size"))
                continue

            infoModel.setProperty(i, "value", directoryInfo.sizeString)
            return
        }
    }

    function displayPath(path)
    {
        const value = String(path || "")

        if (value.startsWith("file://"))
            return decodeURIComponent(value.slice(7))

        return value
    }

    function setData(url)
    {
        control.currentUrl = url
    }
}
