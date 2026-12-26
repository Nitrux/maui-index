import QtQuick
import QtQuick.Controls

import org.mauikit.controls as Maui

Loader
{
    asynchronous: true
    sourceComponent: iteminfo.mime === "image/gif" || iteminfo.mime === "image/avif" ? _animatedImgComponent : _imgComponent

    Component
    {
        id: _animatedImgComponent
        Maui.AnimatedImageViewer
        {
            clip: true
            cache: !safeFolder.contains(currentUrl)
            source: contentUrl
        }
    }

    Component
    {
        id: _imgComponent
        Maui.ImageViewer
        {
            clip: true
            cache: !safeFolder.contains(currentUrl)
            readonly property bool needsThumbnailDecoder: String(iteminfo.mime || "") === "image/webp"

            readonly property string thumbnailSource: String(iteminfo.thumbnail || "")
            readonly property string fullResolutionSource: thumbnailSource.startsWith("image://thumbnailer/priority/")
                ? "image://thumbnailer/preview/" + thumbnailSource.slice("image://thumbnailer/priority/".length)
                : "image://thumbnailer/preview/" + currentUrl

            source: safeFolder.contains(currentUrl) ? contentUrl : needsThumbnailDecoder ? (String(iteminfo.thumbnail || "") || currentUrl)
                : String(currentUrl).startsWith("file:") ? fullResolutionSource : currentUrl
            sourceSize: needsThumbnailDecoder
                ? Qt.size(Math.max(1, width), Math.max(1, height))
                : Qt.size(-1, -1)
        }
    }
}



