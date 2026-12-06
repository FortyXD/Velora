pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Wayland

import qs.modules.ii.background

Variants {
    id: root
    model: Quickshell.screens

    PanelWindow {
        id: panelRoot
        required property var modelData

        screen: modelData
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: widgetCanvas.arranging ? WlrLayer.Overlay : WlrLayer.Bottom
        WlrLayershell.keyboardFocus: widgetCanvas.arranging ? WlrKeyboardFocus.Exclusive
            : GlobalStates.desktopWidgetEditing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        WlrLayershell.namespace: "quickshell:background"
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
        color: "transparent"

        StyledImage { // A video plays underneath instead (LiveWallpaper)
            anchors.fill: parent
            visible: widgetCanvas.arranging || !LiveWallpaper.isVideoPath(Config.options.background.wallpaperPath)
            source: visible ? widgetCanvas.wallpaper : ""
            fillMode: Image.PreserveAspectCrop
        }
        DesktopWidgetCanvas {
            id: widgetCanvas
            anchors.fill: parent
            screenName: panelRoot.modelData?.name ?? ""
            wallpaper: LiveWallpaper.isVideoPath(Config.options.background.wallpaperPath)
                ? Config.options.background.thumbnailPath : Config.options.background.wallpaperPath
        }
    }
}
