import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

import org.mauikit.controls as Maui
import org.mauikit.filebrowsing as FB
import org.maui.index as Index

Maui.SettingsDialog
{
    id: control

    property bool showSafeFolder: false
    onOpened: {
        inx.refreshTerminalShaders()
        if (showSafeFolder)
            control.addPage(safePage)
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

    Maui.SectionGroup
    {
        title: i18n("General")

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Save Session")
            label2.text: i18n("Save and restore tabs.")

            Switch
            {
                checkable: true
                checked:  settings.restoreSession
                onToggled: settings.restoreSession = !settings.restoreSession
            }
        }

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Dynamic Preferences")
            label2.text: i18n("Save custom preferences per directory, otherwise use the default preferences.")

            Switch
            {
                checkable: true
                checked:  settings.dirConf
                onToggled: settings.dirConf = !settings.dirConf
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Global View Type")
            label2.text: i18n("Enable to use the selected view type for every directory.")

            Switch
            {
                checkable: true
                checked: settings.globalViewType
                onToggled: settings.globalViewType = checked
            }
        }

        Maui.FlexSectionItem
        {
            visible: settings.globalViewType
            label1.text: i18n("View Type")
            label2.text: i18n("Select the view type to use globally. This overrides per-directory view types.")
            label2.wrapMode: Text.Wrap

            Maui.ToolActions
            {
                autoExclusive: true
                expanded: true
                display: ToolButton.IconOnly

                Action
                {
                    text: i18n("List")
                    icon.name: "view-list-details"
                    checked: appSettings.viewType === FB.FMList.LIST_VIEW
                    checkable: true
                    onTriggered: appSettings.viewType = FB.FMList.LIST_VIEW
                }

                Action
                {
                    text: i18n("Grid")
                    icon.name: "view-list-icons"
                    checked: appSettings.viewType === FB.FMList.ICON_VIEW
                    checkable: true
                    onTriggered: appSettings.viewType = FB.FMList.ICON_VIEW
                }

                Action
                {
                    text: i18n("Miller Columns")
                    icon.name: "view-split-miller-column"
                    checked: appSettings.viewType === FB.FMList.MILLER_VIEW
                    checkable: true
                    enabled: FB.FMList.MILLER_VIEW !== undefined
                    onTriggered:
                    {
                        if (FB.FMList.MILLER_VIEW !== undefined)
                            appSettings.viewType = FB.FMList.MILLER_VIEW
                    }
                }
            }
        }

        Maui.FlexSectionItem
        {
            visible: Maui.Handy.isLinux
            label1.text: i18n("Move deleted items to Trash")
            label2.text: i18n("Use the Trash action instead of permanently deleting items.")

            Switch
            {
                checkable: true
                checked: settings.deleteToTrash
                onToggled: settings.deleteToTrash = checked
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Replace conflicting files")
            label2.text: i18n("Use Replace instead of Rename when a copied item already exists.")

            Switch
            {
                checkable: true
                checked: settings.replaceConflicts
                onToggled: settings.replaceConflicts = checked
            }
        }

        Maui.FlexSectionItem
        {
            wide: true
            label1.text: i18n("Terminal Executable")
            label2.text: i18n("Executable used for the external 'Open Terminal Here' action.")
            label2.wrapMode: Text.Wrap

            Maui.TextField
            {
                implicitWidth: Maui.Style.units.gridUnit * 10
                Layout.minimumWidth: Maui.Style.units.gridUnit * 8
                Layout.preferredWidth: Maui.Style.units.gridUnit * 10
                placeholderText: "/usr/bin/station"
                text: appSettings.terminalExecutable
                selectByMouse: true
                onTextEdited: appSettings.terminalExecutable = text.trim()
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Previews")

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Autoplay")
            label2.text: i18n("Auto start playing audio and video file previews.")

            Switch
            {
                checkable: true
                checked:  appSettings.autoPlayPreviews
                onToggled: appSettings.autoPlayPreviews = !appSettings.autoPlayPreviews
            }
        }

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Prefer Preview")
            label2.text: i18n("Open files in a preview mode instead of opening them in a dedicated application.")

            Switch
            {
                checkable: true
                checked:  appSettings.previewFiles
                onToggled: appSettings.previewFiles = !appSettings.previewFiles
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Browsing and Navigation")

        Maui.FlexSectionItem
        {
            label1.text: i18n("Thumbnails")
            label2.text: i18n("Show previews of images, videos and PDF files.")

            Switch
            {
                checkable: true
                checked:  settings.showThumbnails
                onToggled: settings.showThumbnails = ! settings.showThumbnails
            }
        }

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Sort")
            label2.text: i18n("Default sorting value.")

            ComboBox
            {
                implicitWidth: Math.max(Maui.Style.units.gridUnit * 7, contentItem.implicitWidth + leftPadding + rightPadding)
                model: [
                    i18n("Type"),
                    i18n("Date"),
                    i18n("Modified"),
                    i18n("Size"),
                    i18n("Name")
                ]
                currentIndex: switch(sortSettings.sortBy)
                              {
                              case FB.FMList.MIME: return 0
                              case FB.FMList.DATE: return 1
                              case FB.FMList.MODIFIED: return 2
                              case FB.FMList.SIZE: return 3
                              case FB.FMList.LABEL: return 4
                              default: return 2
                              }

                onActivated: (index) =>
                {
                    switch(index)
                    {
                    case 0:
                        sortSettings.sortBy = FB.FMList.MIME
                        break
                    case 1:
                        sortSettings.sortBy = FB.FMList.DATE
                        break
                    case 2:
                        sortSettings.sortBy = FB.FMList.MODIFIED
                        break
                    case 3:
                        sortSettings.sortBy = FB.FMList.SIZE
                        break
                    case 4:
                        sortSettings.sortBy = FB.FMList.LABEL
                        break
                    }
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Folders First")
            label2.text: i18n("Show folders before files when sorting.")

            Switch
            {
                checkable: true
                checked: sortSettings.foldersFirst
                onToggled: sortSettings.foldersFirst = checked
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Group")
            label2.text: i18n("Group items by the selected sorting mode.")

            Switch
            {
                checkable: true
                checked: sortSettings.group
                onToggled: sortSettings.group = checked
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Interface")

        Maui.FlexSectionItem
        {
            label1.text: i18n("Grid Items Size")
            label2.text: i18n("Size of the grid view.")

            Maui.ToolActions
            {
                expanded: true
                autoExclusive: true
                display: ToolButton.TextOnly

                Action
                {
                    text: i18n("M")
                    checked: appSettings.gridSize === 1
                    onTriggered: appSettings.gridSize = 1
                }

                Action
                {
                    text: i18n("L")
                    checked: appSettings.gridSize === 2
                    onTriggered: appSettings.gridSize = 2
                }

                Action
                {
                    text: i18n("X")
                    checked: appSettings.gridSize === 3
                    onTriggered: appSettings.gridSize = 3
                }

                Action
                {
                    text: i18n("XL")
                    checked: appSettings.gridSize === 4
                    onTriggered: appSettings.gridSize = 4
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("List Items Size")
            label2.text: i18n("Size of the list view.")

            Maui.ToolActions
            {
                expanded: true
                autoExclusive: true
                display: ToolButton.TextOnly

                Action
                {
                    text: i18n("S")
                    onTriggered: appSettings.listSize = 0
                    checked: appSettings.listSize === 0
                }

                Action
                {
                    text: i18n("M")
                    onTriggered: appSettings.listSize = 1
                    checked: appSettings.listSize === 1
                }

                Action
                {
                    text: i18n("L")
                    onTriggered: appSettings.listSize = 2
                    checked: appSettings.listSize === 2
                }

                Action
                {
                    text: i18n("X")
                    onTriggered: appSettings.listSize = 3
                    checked: appSettings.listSize === 3
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Overview")
            label2.text: i18n("Use overview mode as default on launch.")

            Switch
            {
                checked:  appSettings.overviewStart
                onToggled: appSettings.overviewStart = !appSettings.overviewStart
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Actions Bar")
            label2.text: i18n("Show the actions bar in the main view. Otherwise it will be shown in the application menu.")

            Switch
            {
                checked:  appSettings.showActionsBar
                onToggled: appSettings.showActionsBar = !appSettings.showActionsBar
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Sidebar")

        Maui.FlexSectionItem
        {
            label1.text: i18n("User Directories")
            label2.text: i18n("Access to user directories from the sidebar.")

            Switch
            {
                checkable: true
                checked: appSettings.quickSidebarSection
                onToggled: appSettings.quickSidebarSection = !appSettings.quickSidebarSection
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Bookmarks")
            label2.text: i18n("Access to saved directories.")

            Switch
            {
                checkable: true
                checked: appSettings.hasSidebarSection(String(FB.FMList.BOOKMARKS_PATH))
                onToggled:
                {
                    toggleSection(String(FB.FMList.BOOKMARKS_PATH))
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Remote")
            label2.text: i18n("Access to network directories.")

            Switch
            {
                checkable: true
                checked: appSettings.hasSidebarSection(String(FB.FMList.REMOTE_PATH))
                onToggled:
                {
                    toggleSection(String(FB.FMList.REMOTE_PATH))
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Removable")
            label2.text: i18n("Access to external storage, such as USB drives.")

            Switch
            {
                checkable: true
                checked: appSettings.hasSidebarSection(String(FB.FMList.REMOVABLE_PATH))
                onToggled:
                {
                    toggleSection(String(FB.FMList.REMOVABLE_PATH))
                }
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Storage Partitions")
            label2.text: i18n("Show partitions under Storage in the sidebar.")

            Switch
            {
                checkable: true
                checked: appSettings.showStoragePartitions
                onToggled: appSettings.showStoragePartitions = !appSettings.showStoragePartitions
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Security")

        Maui.FlexSectionItem
        {
            label1.text: i18n("Safe Folder")
            label2.text: i18n("Manage automatic locking and your passphrase.")
            ToolButton
            {
                icon.name: "go-next"
                onClicked: control.addPage(safePage)
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Storage Sharing")
            label2.text: i18n("Share storage between devices with Fling™.")
            ToolButton
            {
                icon.name: "go-next"
                onClicked: control.addPage(_storageSharingPage)
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Network Credentials")
            label2.text: i18n("Manage saved server passwords.")

            ToolButton
            {
                checkable: true
                icon.name: "go-next"
                onToggled: control.addPage(_networkCredentialsPageComponent)
            }
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Advanced")

        Maui.FlexSectionItem
        {
            label1.text: i18n("Fling STUN server")
            label2.text: appSettings.flingStunServer.length
                ? i18n("Optional. The server sees your IP address. Files go directly to the other device.")
                : i18n("Cloudflare or Google can see your IP address. Files go directly to the other device.")
            label2.wrapMode: Text.Wrap
            Switch
            {
                checked: appSettings.flingStunEnabled
                onToggled: appSettings.flingStunEnabled = checked
            }
        }

        Maui.TextField
        {
            Layout.fillWidth: true
            enabled: appSettings.flingStunEnabled
            placeholderText: i18n("Automatic (Cloudflare, then Google)")
            Accessible.name: i18n("Fling STUN server")
            text: appSettings.flingStunServer
            onTextEdited: appSettings.flingStunServer = text.trim()
            onCleared: appSettings.flingStunServer = ""
        }
    }

    Maui.SectionGroup
    {
        title: i18n("Embedded Terminal")

        Maui.FlexSectionItem
        {
            label1.text:  i18n("Sync Work Directory")
            label2.text: i18n("Keep the embedded terminal working directory synced with the browser location.")

            Switch
            {
                checkable: true
                checked:  settings.syncTerminal
                onToggled: settings.syncTerminal = !settings.syncTerminal
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Terminal Font")
            label2.text: i18n("Font family and size.")

            ToolButton
            {
                checkable: true
                icon.name: "go-next"
                onToggled: control.addPage(_terminalFontPageComponent)
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Color Scheme")
            label2.text: i18n("Change the color scheme of the embedded terminal.")

            ToolButton
            {
                checkable: true
                icon.name: "go-next"
                onToggled: control.addPage(_terminalColorSchemesPageComponent)
            }
        }

        Maui.FlexSectionItem
        {
            label1.text: i18n("Terminal Shader")
            label2.text: root.currentSplit && root.currentSplit.terminalShaderError.length > 0
                         ? root.currentSplit.terminalShaderError
                         : i18n("Add visual effects, such as animated cursor trails.")

            ComboBox
            {
                model:
                {
                    const shaders = inx.terminalShaders
                    const labels = []
                    for (let i = 0; i < shaders.length; ++i)
                        labels.push(shaders[i].name)
                    return labels
                }
                currentIndex:
                {
                    const shaders = inx.terminalShaders
                    for (let i = 0; i < shaders.length; ++i)
                        if (shaders[i].fileName === appSettings.terminalShaderFile)
                            return i
                    return 0
                }
                onActivated: (index) => appSettings.terminalShaderFile = inx.terminalShaders[index].fileName
            }
        }
    }

    Component
    {
        id: safePage
        Maui.SettingsPage
        {
            title: i18n("Safe Folder")
            ColumnLayout
            {
                Layout.fillWidth: true
                spacing: Maui.Style.space.small
                Maui.FlexSectionItem
                {
                    label1.text: i18n("Lock after inactivity")
                    label2.text: i18n("Time since your last interaction with Index.")
                    label1.wrapMode: Text.Wrap
                    label2.wrapMode: Text.Wrap
                    ComboBox
                    {
                        implicitContentWidthPolicy: ComboBox.WidestText
                        implicitWidth: implicitContentWidth + leftPadding + rightPadding + implicitIndicatorWidth + spacing
                        readonly property var minutes: [0, 1, 5, 15, 30, 60]
                        model: [i18n("Never"), i18n("1 minute"), i18n("5 minutes"), i18n("15 minutes"), i18n("30 minutes"), i18n("1 hour")]
                        currentIndex: minutes.indexOf(Number(safeFolder.preferences.idle))
                        onActivated: index => safeFolder.setPreference("idle", minutes[index])
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Lock when Index closes")
                    label2.text: i18n("Lock the folder when you close the last window.")
                    label2.wrapMode: Text.Wrap
                    Switch
                    {
                        checked: safeFolder.preferences.close
                        onToggled: safeFolder.setPreference("close", checked)
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Lock when the session locks")
                    label2.text: i18n("Require the passphrase again after unlocking the screen.")
                    label2.wrapMode: Text.Wrap
                    Switch
                    {
                        checked: safeFolder.preferences.session
                        onToggled: safeFolder.setPreference("session", checked)
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Lock before suspend")
                    label2.text: i18n("Try to lock the folder before the computer goes to sleep.")
                    label2.wrapMode: Text.Wrap
                    Switch
                    {
                        checked: safeFolder.preferences.sleep
                        onToggled: safeFolder.setPreference("sleep", checked)
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Change Passphrase")
                    label2.text: i18n("Enter your current passphrase to set a new one.")
                    label2.wrapMode: Text.Wrap
                    Button
                    {
                        text: i18n("Change")
                        enabled: safeFolder.initialized && !safeFolder.busy && !safeFolder.locking
                        onClicked: safeAuth.createObject(root, {changing: true}).open()
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Reset Safe Folder")
                    label2.text: i18n("Permanently delete all contents and start over without the current passphrase.")
                    label2.wrapMode: Text.Wrap
                    Button
                    {
                        text: i18n("Reset")
                        enabled: safeFolder.initialized && !safeFolder.busy && !safeFolder.locking
                        onClicked: resetConfirmation.open()

                        Maui.InfoDialog
                        {
                            id: resetConfirmation
                            title: i18n("Reset Safe Folder?")
                            template.iconSource: "dialog-warning"
                            message: i18n("All files and folders stored in Safe Folder will be permanently deleted. This action cannot be undone.")
                            standardButtons: Dialog.Discard | Dialog.Cancel
                            Component.onCompleted: standardButton(Dialog.Discard).text = i18n("Reset")
                            onDiscarded: {
                                close()
                                safeFolder.reset()
                            }
                        }
                    }
                }
            }
        }
    }

    Component
    {
        id: storageAdvancedPage
        Maui.SettingsPage
        {
            title: i18n("Advanced Settings")
            ColumnLayout
            {
                Layout.fillWidth: true
                spacing: Maui.Style.space.small

                CheckBox
                {
                    text: i18n("Show VPNs and virtual networks")
                    enabled: !sharedStorage.enabled && !storageNetwork.starting
                    checked: storageNetwork.includeVirtual
                    onToggled: storageNetwork.includeVirtual = checked
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Firewall timeout")
                    label2.text: i18n("How long each temporary firewall rule lasts.")
                    label1.wrapMode: Text.Wrap
                    label2.wrapMode: Text.Wrap
                    ComboBox
                    {
                        enabled: !sharedStorage.enabled && !storageNetwork.starting
                        implicitContentWidthPolicy: ComboBox.WidestText
                        implicitWidth: implicitContentWidth + leftPadding + rightPadding + implicitIndicatorWidth + spacing
                        readonly property var minutes: [1, 5, 10, 15, 30, 60]
                        model: [i18n("1 minute"), i18n("5 minutes"), i18n("10 minutes"), i18n("15 minutes"), i18n("30 minutes"), i18n("1 hour")]
                        currentIndex: minutes.indexOf(storageFirewall.timeoutMinutes)
                        onActivated: index => storageFirewall.timeoutMinutes = minutes[index]
                    }
                }
            }
        }
    }

    Component
    {
        id: _storageSharingPage

        Maui.SettingsPage
        {
            id: sharing
            Component.onCompleted: storageNetwork.inspect(true)
            Component.onDestruction: storageNetwork.inspect(false)
            title: i18n("Storage Sharing")
            property string deviceId: sharedStorage.devices.length === 1 ? sharedStorage.devices[0].id : ""
            readonly property var device: sharedStorage.devices.find(entry => entry.id === deviceId)
            property string feedback: ""

            function result(ok, message)
            {
                feedback = ok ? "" : message
            }

            ColumnLayout
            {
                Layout.fillWidth: true
                spacing: Maui.Style.space.small

                Maui.FlexSectionItem
                {
                    Layout.fillWidth: true
                    visible: !!sharedStorage.startupError
                    flat: false
                    iconSource: sharedStorage.deviceId ? "emblem-warning" : "emblem-error"
                    label1.text: sharedStorage.deviceId ? i18n("Storage Sharing") : i18n("Device identity unavailable")
                    label2.wrapMode: Text.Wrap
                    label2.text: {
                        switch (sharedStorage.startupError) {
                        case "busy": return i18n("Another session is using this identity. Index will retry automatically.")
                        case "directory":
                        case "lock": return i18n("Check access to the storage configuration directory.")
                        case "identity": return i18n("Check the identity file and its permissions.")
                        case "network": return i18n("No network available.")
                        case "listen": return i18n("No storage port is available. Close another sharing session and try again.")
                        case "discovery": return i18n("Discovery is unavailable.")
                        default: return i18n("Could not start storage sharing.")
                        }
                    }
                    Button
                    {
                        visible: !sharedStorage.deviceId && sharedStorage.startupError !== "busy"
                        text: i18n("Retry")
                        onClicked: sharedStorage.retryIdentity()
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Share on the Local Network")
                    label2.text: sharedStorage.enabled ? i18n("Share folders with authorized devices.")
                        : storageNetwork.starting ? i18n("Checking the network…")
                        : i18n("Enable sharing on both devices.")
                    label2.wrapMode: Text.Wrap
                    Switch
                    {
                        checked: sharedStorage.enabled || storageNetwork.starting
                        enabled: !storageNetwork.starting && (sharedStorage.enabled
                            || (sharedStorage.deviceId.length > 0 && storageNetwork.selected >= 0))
                        onToggled: {
                            if (checked) {
                                sharing.feedback = ""
                                storageNetwork.start()
                                checked = Qt.binding(() => sharedStorage.enabled || storageNetwork.starting)
                            } else {
                                sharedStorage.stop()
                            }
                        }
                    }
                }

                Maui.FlexSectionItem
                {
                    Layout.fillWidth: true
                    visible: sharedStorage.enabled && storageFirewall.message.length > 0
                    flat: false
                    iconSource: "emblem-warning"
                    label1.text: i18n("Firewall access")
                    label2.text: storageFirewall.message
                    label2.wrapMode: Text.Wrap
                    Button
                    {
                        visible: storageFirewall.canRequest
                        text: storageFirewall && storageFirewall.needsCheck ? i18n("Retry") : i18n("Allow")
                        onClicked: storageFirewall.allow()
                    }
                }

                Maui.FlexSectionItem
                {
                    id: networkRow
                    label1.text: i18n("Network")
                    label2.text: storageNetwork.selected < 0 ? i18n("No network available.")
                        : i18n("Sharing stops when the connection changes.")
                    label2.wrapMode: Text.Wrap

                    ComboBox
                    {
                        implicitWidth: (networkRow.availableWidth - networkRow.spacing) / 2
                        visible: storageNetwork.selected >= 0
                        enabled: !sharedStorage.enabled && !storageNetwork.starting
                        model: storageNetwork.networks
                        currentIndex: storageNetwork.selected
                        onActivated: index => storageNetwork.selectNetwork(index)
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Devices")
                    label2.text: i18n("Manage authorized devices and shared folders.")
                    label2.wrapMode: Text.Wrap
                    ToolButton
                    {
                        icon.name: "go-next"
                        Accessible.name: i18n("Devices")
                        onClicked: control.addPage(storageDevicesPage, {sharing: sharing})
                    }
                }

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Advanced Settings")
                    label2.text: i18n("Manage virtual networks and the firewall timeout.")
                    label2.wrapMode: Text.Wrap
                    ToolButton
                    {
                        icon.name: "go-next"
                        Accessible.name: i18n("Advanced Settings")
                        onClicked: control.addPage(storageAdvancedPage)
                    }
                }
            }
        }
    }

    Component
    {
        id: storageDevicesPage

        Maui.SettingsPage
        {
            id: devicesPage
            required property Maui.SettingsPage sharing
            title: i18n("Devices")

            ColumnLayout
            {
                Layout.fillWidth: true
                spacing: Maui.Style.space.small

                Maui.FlexSectionItem
                {
                    label1.text: i18n("This Device")
                    label2.text: storageHostName
                    label2.textFormat: Text.PlainText
                    Button
                    {
                        text: i18n("Copy ID")
                        enabled: sharedStorage.deviceId.length > 0
                        onClicked: Maui.Handy.copyToClipboard({"text": sharedStorage.deviceId}, false)
                    }
                }

                Maui.FlexSectionItem
                {
                    visible: sharedStorage.devices.length > 0
                    label1.text: i18n("Authorized Devices")
                }

                Repeater
                {
                    model: sharedStorage.devices
                    Maui.ListBrowserDelegate
                    {
                        id: deviceRow
                        required property var modelData
                        Layout.fillWidth: true
                        iconSource: "computer"
                        label1.text: modelData.name
                        label1.textFormat: Text.PlainText
                        Accessible.description: root.sharedDeviceStatus(modelData)
                        isCurrentItem: sharing.deviceId === modelData.id
                        onClicked: sharing.deviceId = modelData.id

                        Rectangle
                        {
                            implicitWidth: Maui.Style.iconSizes.small
                            implicitHeight: implicitWidth
                            radius: width / 2
                            color: root.sharedDeviceColor(deviceRow.modelData)
                            ToolTip.text: root.sharedDeviceStatus(deviceRow.modelData)
                            ToolTip.visible: deviceRow.hovered || deviceRow.visualFocus
                        }

                        ToolButton
                        {
                            icon.name: "list-remove"
                            text: i18n("Revoke Device Access")
                            display: ToolButton.IconOnly
                            ToolTip.text: text
                            ToolTip.visible: hovered || visualFocus
                            onClicked: {
                                const peer = deviceRow.modelData.id
                                const ok = sharedStorage.revoke(peer)
                                sharing.result(ok, i18n("Could not revoke access."))
                                if (ok && sharing.deviceId === peer)
                                    sharing.deviceId = ""
                            }
                        }
                    }
                }

                Button
                {
                    Layout.fillWidth: true
                    text: i18n("Add Device")
                    enabled: !!sharedStorage.deviceId
                    onClicked: addDeviceDialog.open()
                }

                Maui.InfoDialog
                {
                    id: addDeviceDialog
                    title: i18n("Add Device")
                    padding: 0
                    spacing: Maui.Style.space.small
                    width: parent ? Math.min(implicitWidth, parent.width - leftMargin - rightMargin) : implicitWidth
                    height: parent ? Math.min(implicitHeight, parent.height - topMargin - bottomMargin) : implicitHeight
                    Binding
                    {
                        target: addDeviceDialog.contentItem
                        property: "rightPadding"
                        value: Maui.Style.contentMargins + addDeviceDialog.contentItem.effectiveScrollBarWidth
                    }
                    Binding
                    {
                        target: addDeviceDialog.footer
                        property: "padding"
                        value: Maui.Style.contentMargins
                    }
                    readonly property string peer: peerId.text.trim()
                    readonly property bool validId: /^[0-9a-f]{64}$/.test(peer)
                        && peer !== sharedStorage.deviceId && !sharedStorage.devices.some(device => device.id === peer)
                    property bool failed: false
                    standardButtons: Dialog.Apply | Dialog.Cancel
                    Component.onCompleted: {
                        const button = standardButton(Dialog.Apply)
                        button.text = i18n("Authorize")
                        button.Maui.Controls.status = Maui.Controls.Positive
                        button.enabled = Qt.binding(() => !!sharedStorage.deviceId && addDeviceDialog.validId
                            && deviceName.text.trim().length > 0)
                    }
                    onOpened: deviceName.forceActiveFocus()
                    onClosed: {
                        deviceName.clear()
                        peerId.clear()
                        failed = false
                    }
                    onApplied: {
                        if (!sharedStorage.authorize(peer, deviceName.text.trim())) {
                            failed = true
                            return
                        }
                        sharing.deviceId = peer
                        sharing.feedback = ""
                        close()
                    }

                    Maui.FlexSectionItem
                    {
                        id: deviceNameRow
                        Layout.fillWidth: true
                        wide: false
                        flat: true
                        leftPadding: 0
                        rightPadding: 0
                        label1.text: i18n("Other device’s name")
                        label2.text: i18n("Choose a name for the sidebar.")
                        label2.wrapMode: Text.WordWrap

                        Maui.TextField
                        {
                            id: deviceName
                            Layout.fillWidth: true
                            maximumLength: 128
                            Accessible.name: deviceNameRow.label1.text
                            Accessible.description: deviceNameRow.label2.text
                            onTextEdited: addDeviceDialog.failed = false
                        }
                    }

                    Maui.FlexSectionItem
                    {
                        id: peerIdRow
                        Layout.fillWidth: true
                        wide: false
                        flat: true
                        leftPadding: 0
                        rightPadding: 0
                        label1.text: i18n("Other device’s ID")
                        label2.text: i18n("Paste the ID from the other device. Repeat on both devices.")
                        label2.wrapMode: Text.WordWrap

                        Maui.TextField
                        {
                            id: peerId
                            Layout.fillWidth: true
                            Accessible.name: peerIdRow.label1.text
                            Accessible.description: peerIdRow.label2.text
                            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                            onTextEdited: addDeviceDialog.failed = false
                        }
                    }

                    Maui.FlexSectionItem
                    {
                        Layout.fillWidth: true
                        visible: addDeviceDialog.failed || (addDeviceDialog.peer.length > 0 && !addDeviceDialog.validId)
                        flat: false
                        iconSource: "emblem-error"
                        label1.text: i18n("Other device’s ID")
                        label2.text: i18n("Check the device ID and make sure it is not already authorized.")
                        label2.wrapMode: Text.Wrap
                    }
                }
            }

            Maui.SectionGroup
            {
                visible: !!sharing.device
                template.visible: false
                topPadding: 0

                Maui.FlexSectionItem
                {
                    label1.text: sharing.device ? i18n("Shared with %1", sharing.device.name) : ""
                    label1.textFormat: Text.PlainText
                    label2.text: i18n("Choose folders on this computer to share with the selected device.")
                    label2.wrapMode: Text.Wrap
                }

                Repeater
                {
                    model: sharing.device ? Object.keys(sharing.device.folders) : []
                    Maui.FlexSectionItem
                    {
                        id: parentGrant
                        required property string modelData
                        readonly property var grant: sharing.device ? sharing.device.folders[modelData] : null
                        iconSource: "folder"
                        label1.text: modelData
                        label1.textFormat: Text.PlainText
                        label2.text: grant ? grant.path : ""
                        label2.textFormat: Text.PlainText
                        Switch
                        {
                            text: i18n("Write")
                            ToolTip.text: i18n("Changing permissions disconnects this device. Write access allows creating, renaming and deleting files.")
                            ToolTip.visible: hovered || visualFocus
                            Accessible.description: ToolTip.text
                            checked: !!parentGrant.grant && parentGrant.grant.writable
                            onToggled: sharing.result(sharedStorage.shareFolder(sharing.deviceId, parentGrant.modelData,
                                sharedFiles.folderUrl(parentGrant.grant.path), checked), i18n("Could not change permissions."))
                        }
                        ToolButton
                        {
                            icon.name: "list-remove"
                            text: i18n("Stop Sharing")
                            display: ToolButton.IconOnly
                            onClicked: {
                                const message = i18n("Could not stop sharing the folder.")
                                sharing.result(sharedStorage.unshareFolder(sharing.deviceId, parentGrant.modelData), message)
                            }
                        }
                    }
                }

                Button
                {
                    Layout.fillWidth: true
                    text: i18n("Add Folder")
                    enabled: !!sharing.device
                    onClicked: folderPicker.createObject(devicesPage, {peer: sharing.deviceId}).open()
                }
            }

            Label
            {
                Layout.fillWidth: true
                visible: text.length > 0
                text: sharing.feedback
                wrapMode: Text.Wrap
            }

            Component
            {
                id: folderPicker
                FB.FileDialog
                {
                    required property string peer
                    singleSelection: true
                    mode: FB.FileDialog.Modes.Open
                    browser.settings.onlyDirs: true
                    onUrlsSelected: urls => {
                        const name = urls.length === 1 ? sharedFiles.folderName(urls[0]) : ""
                        const ok = urls.length === 1 && sharing.device && sharing.device.id === peer
                            && !Object.keys(sharing.device.folders).includes(name)
                            && sharedStorage.shareFolder(peer, name, urls[0], false)
                        sharing.result(ok, i18n("Choose a local folder that can be shared."))
                    }
                    onClosed: destroy()
                }
            }
        }
    }

    Component
    {
        id: _networkCredentialsPageComponent

        Maui.SettingsPage
        {
            title: i18n("Network credentials")

            Maui.SectionItem
            {
                label1.text: i18n("Secret Service")
                label2.text: Index.NetworkPasswordManager.available
                              ? i18n("Passwords are stored in the system Secret Service.")
                              : i18n("No system Secret Service is available; passwords cannot be stored.")
                label2.wrapMode: Text.Wrap
            }

            ColumnLayout
            {
                Layout.fillWidth: true
                spacing: Maui.Style.space.small

                Maui.FlexSectionItem
                {
                    label1.text: i18n("Saved servers")
                    label2.text: i18n("Manage stored server credentials.")
                    label2.wrapMode: Text.Wrap
                }

                Repeater
                {
                    model: appSettings.networkServers

                    delegate: Maui.FlexSectionItem
                    {
                        id: credentialItem
                        required property var modelData
                        property bool hasPassword: Index.NetworkPasswordManager.revision >= 0
                                                   && modelData.username
                                                   && Index.NetworkPasswordManager.hasCredentials(modelData.protocol, control.cleanNetworkAddress(modelData.address), modelData.username)

                        label1.text: control.cleanNetworkAddress(modelData.address)
                        label2.text: modelData.protocol.toUpperCase() + (modelData.username ? " • " + modelData.username : "")
                        label2.wrapMode: Text.Wrap

                        Button
                        {
                            text: i18n("Edit")
                            onClicked: Maui.App.rootComponent.openNetworkDialog(modelData, false, 0, true)
                        }

                        Button
                        {
                            text: hasPassword ? i18n("Forget") : i18n("Remove")
                            onClicked:
                            {
                                if (hasPassword)
                                {
                                    if (Index.NetworkPasswordManager.remove(modelData.protocol, control.cleanNetworkAddress(modelData.address), modelData.username))
                                        credentialItem.hasPassword = false
                                }
                                else
                                    Maui.App.rootComponent.removeNetworkServer(modelData)
                            }
                        }
                    }
                }
            }
        }
    }

    Component
    {
        id: _terminalColorSchemesPageComponent
        TerminalColorSchemes {}
    }

    Component
    {
        id: _terminalFontPageComponent

        Maui.SettingsPage
        {
            title: i18n("Font")

            Maui.FontPicker
            {
                Layout.fillWidth: true
                mfont: appSettings.terminalFont
                model.onlyMonospaced: true
                showStyle: false

                onFontModified: function(selectedFont)
                {
                    appSettings.terminalFont = selectedFont
                }
            }
        }
    }
}
