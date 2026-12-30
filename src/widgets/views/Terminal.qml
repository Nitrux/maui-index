// Copyright 2018-2020 Camilo Higuita <milo.h@aol.com>
// Copyright 2018-2020 Nitrux Latinoamericana S.C.
//
// SPDX-License-Identifier: GPL-3.0-or-later

import QtQuick.Controls
import org.mauikit.controls as Maui
import org.mauikit.terminal as Term

Term.Terminal
{
    id: control
    Maui.Theme.colorSet: Maui.Theme.Window
    Maui.Theme.inherit: false
    focus: false
    focusPolicy: Qt.ClickFocus
    showSelectionPreviewInContextMenu: false
    session.initialWorkingDirectory: terminalLoader.workingDirectory
    kterminal.font: appSettings.terminalFont
    kterminal.colorScheme: appSettings.terminalColorScheme
    customShader: root.terminalShader

    onUrlsDropped: (urls) =>
                   {
                       var str = ""
                       for(var i in urls)
                       str = str + String(urls[i]).replace("file://", "")+ " "

                       control.session.sendText(str)
                   }

    menu : Action
    {
        text: i18n("Sync")
        shortcut: "Ctrl+."
        onTriggered: syncTerminal()
    }

    onKeyPressed: (event) =>
                  {
                      if(event.key == Qt.Key_F4)
                      {
                          toogleTerminal()
                          event.accepted = true
                      }
                  }
}
