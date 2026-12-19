import QtQuick
import QtQuick.Controls

import org.mauikit.controls as Maui
import org.mauikit.texteditor as TE
import org.maui.index as Index

TE.TextViewer
{
    id: control
    readonly property url previewUrl: currentUrl
    onPreviewUrlChanged: textPreview.loadTextPreview(previewUrl)
    Component.onCompleted: textPreview.loadTextPreview(previewUrl)
    body.text: textPreview.text
    body.width: control.width
    body.wrapMode: TextEdit.Wrap

    footBar.visible: textPreview.truncated
    footBar.leftContent: Maui.LabelDelegate
    {
        text: i18n("Showing the first %1", Maui.Handy.formatSize(64 * 1024))
    }

    function updateDetails()
    {
        for (var i = infoModel.count - 1; i >= 0; --i)
            if (["Length", "Line Count"].indexOf(infoModel.get(i).key) >= 0)
                infoModel.remove(i)
        infoModel.insert(0, {key:"Length", value: textPreview.text.length.toString()})
        infoModel.insert(0, {key:"Line Count", value: control.body.lineCount.toString()})
    }

    Index.FilePreviewProvider
    {
        id: textPreview
        onTextChanged: Qt.callLater(control.updateDetails)
    }
}
