/*
 *   Copyright 2018 Camilo Higuita <milo.h@aol.com>
 *
 *   This program is free software; you can redistribute it and/or modify
 *   it under the terms of the GNU Library General Public License as
 *   published by the Free Software Foundation; either version 2, or
 *   (at your option) any later version.
 *
 *   This program is distributed in the hope that it will be useful,
 *   but WITHOUT ANY WARRANTY; without even the implied warranty of
 *   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *   GNU General Public License for more details
 *
 *   You should have received a copy of the GNU Library General Public
 *   License along with this program; if not, write to the
 *   Free Software Foundation, Inc.,
 *   51 Franklin Street, Fifth Floor, Boston, MA  02110-1301, USA.
 */

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.mauikit.controls as Maui

import org.maui.index as Index

Item
{
    id: control
    focus: false
    focusPolicy: Qt.NoFocus

    property int preferredWidth: visible && item ? Math.max(500, item.implicitWidth) : 0

    Behavior on preferredWidth
    {
        NumberAnimation
        {
            duration: Maui.Style.units.shortDuration
            easing.type: Easing.InOutQuad
        }
    }

    implicitHeight: _loader.item ? _loader.item.implicitHeight : 0
    implicitWidth: preferredWidth
    /**
      * url : string
      */
    property url url
    readonly property string safeRoot: safeFolder.mountPath.toString()
    readonly property string trashLabel: i18nd("mauikitfilebrowsing", "Trash")
    readonly property string safeLabel: i18n("Safe Folder")
    readonly property string breadcrumbPath: {
        const path = url.toString()
        if (path === safeRoot || path.startsWith(safeRoot + "/"))
            return "safe:/" + path.slice(safeRoot.length + 1)
        return path
    }

    /**
      * pathEntry : bool
      */
    property bool pathEntry: false

    /**
      * item : Item
      */
    readonly property alias item : _loader.item

    /**
      * pathChanged :
      */
    signal pathChanged(string path)

    /**
      * homeClicked :
      */
    signal homeClicked()

    /**
      * placeClicked :
      */
    signal placeClicked(string path)

    /**
      * placeRightClicked :
      */
    signal placeRightClicked(string path)

    Loader
    {
        id: _loader
        anchors.fill: parent
        asynchronous: true
        sourceComponent: Item
        {
            implicitWidth: _layout.implicitWidth
            implicitHeight: entry.implicitHeight

            Maui.TextField
            {
                id: entry
                anchors.fill: parent
                visible: pathEntry
                enabled: visible
                text: control.displayPath(control.breadcrumbPath)
                inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                implicitWidth: 500
                horizontalAlignment: Qt.AlignLeft
                onAccepted:
                {
                    pathChanged(control.normalizePathInput(text))
                }

                onActiveFocusChanged:
                {
                    if(!entry.activeFocus)
                    {
                        control.pathEntry = false
                    }
                }


                actions: Action
                {
                    icon.name: "go-next"
                    icon.color: control.Maui.Theme.textColor
                    onTriggered:
                    {
                        entry.accepted()
                    }
                }

                onVisibleChanged:
                {
                    if(visible)
                    {
                        entry.forceActiveFocus()
                        entry.selectAll()
                    }
                }

                Keys.enabled: true
                Keys.onEscapePressed: control.pathEntry = false
            }

            ScrollView
            {
                id: _layout
                visible: opacity > 0

                opacity: pathEntry ? 0 : 1

                Behavior on opacity
                {
                    NumberAnimation
                    {
                        duration: Maui.Style.units.longDuration
                        easing.type: Easing.InOutQuad
                    }
                }

                anchors.fill: parent

                Maui.Controls.orientation: Qt.Horizontal
                implicitWidth: Math.max(500, _listView.contentWidth + (_contentWrapper.sideInset * 2))

                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ScrollBar.vertical.policy: ScrollBar.AlwaysOff

                padding: 0
                contentWidth: _contentWrapper.width
                contentHeight: _contentWrapper.height

                background: Rectangle
                {
                    radius: Maui.Style.radiusV
                    color: _hoverHandler.hovered ? Maui.Theme.hoverColor : Maui.Theme.alternateBackgroundColor
                    border.color: Qt.rgba(Maui.Theme.textColor.r, Maui.Theme.textColor.g, Maui.Theme.textColor.b, 0.15)
                    border.width: 1
                }

                Item
                {
                    id: _contentWrapper
                    readonly property int sideInset: 1
                    implicitWidth: _listView.contentWidth + (sideInset * 2)
                    width: Math.max(_layout.availableWidth, implicitWidth)
                    height: _layout.availableHeight

                    Item
                    {
                        id: _rightEdgeMarker
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                        width: 1
                        visible: false
                    }

                    ListView
                    {
                        id: _listView

                        x: _contentWrapper.sideInset
                        width: _contentWrapper.width - (_contentWrapper.sideInset * 2)
                        height: parent.height

                        TapHandler
                        {
                            onTapped: control.showEntryBar()
                        }

                        HoverHandler
                        {
                            id: _hoverHandler
                        }

                        Maui.Theme.colorSet: control.Maui.Theme.colorSet
                        Maui.Theme.inherit: false

                        orientation: ListView.Horizontal
                        clip: true
                        spacing: -6
                        readonly property real rightEdgeX: _rightEdgeMarker.x - _listView.x
                        currentIndex: _pathList.count - 1

                        Component.onCompleted:
                        {
                            _listView.currentIndex = Qt.binding( ()=>{return  _pathList.count - 1} )
                            _layout.implicitHeight = Qt.binding(() => {
                                const lastItem = _listView.itemAtIndex(_pathList.count - 1)
                                return lastItem ? lastItem.implicitHeight : 0
                            })
                        }

                        focus: true
                        interactive: Maui.Handy.isTouch
                        highlightFollowsCurrentItem: true
                        snapMode: ListView.NoSnap

                        boundsBehavior: Flickable.StopAtBounds
                        boundsMovement :Flickable.StopAtBounds

                        ListView.onAdd: _listView.positionViewAtEnd()
                        ListView.onRemove: _listView.positionViewAtEnd()

                        model: Maui.BaseModel
                        {
                            id: _pathModel
                            list: Index.PathList
                            {
                                id: _pathList
                                path: control.breadcrumbPath
                            }
                        }

                        delegate: PathBarDelegate
                        {
                            height: ListView.view.height
                            readonly property string location: model.path.startsWith("safe:/")
                                ? control.safeRoot + model.path.slice(5).replace(/^\/$/, "") : model.path
                            text: /^shared:\/[^/]+$/.test(model.path)
                                ? (sharedStorage.devices.find(device => device.id === model.label)?.name || model.label)
                                : model.path === "trash:/" ? control.trashLabel
                                : model.path === "safe:/" ? control.safeLabel : model.label
                            delegateIndex: index
                            tooltipText: control.displayPath(model.path)
                            width: Math.max(Maui.Style.iconSizes.medium * 2, implicitWidth)

                            onClicked:
                            {
                                control.placeClicked(location)
                            }

                            onRightClicked:
                            {
                                control.placeRightClicked(location)
                            }

                            onPressAndHold:
                            {
                                control.placeRightClicked(location)
                            }
                        }
                    }
                }
            }
        }
    }

    /**
      *
      */
    function showEntryBar()
    {
        control.pathEntry = !control.pathEntry
    }

    function displayPath(path)
    {
        const value = path ? path.toString() : ""
        if (value.startsWith("trash:/"))
            return control.trashLabel + decodeURIComponent(value.slice(6)).replace(/^\/+$/, "")
        if (value.startsWith("safe:/"))
            return control.safeLabel + decodeURIComponent(value.slice(5)).replace(/^\/$/, "")
        if(value.startsWith("file://"))
            return decodeURIComponent(value.replace(/^file:\/\//, ""))

        return value.replace(/^([^:]+:\/\/)(?:[^/@]*@)/, "$1")
    }

    function normalizePathInput(path)
    {
        const value = path ? path.toString().trim() : ""

        if (control.breadcrumbPath.startsWith("trash:/") && (value === control.trashLabel || value.startsWith(control.trashLabel + "/")))
            return "trash:/" + value.slice(control.trashLabel.length + 1).split("/").map(part => encodeURIComponent(part)).join("/")

        if (control.breadcrumbPath.startsWith("safe:/") && (value === control.safeLabel || value.startsWith(control.safeLabel + "/")))
            return control.safeRoot + value.slice(control.safeLabel.length).split("/").map(part => encodeURIComponent(part)).join("/")

        if(value.startsWith("/") && !value.startsWith("//"))
            return "file://" + encodeURI(value)

        return value
    }
}
