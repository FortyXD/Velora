pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.modules.common
import qs.modules.common.widgets
import qs.services

Variants {
    model: Quickshell.screens
    PanelWindow {
        id: panel
        required property ShellScreen modelData
        readonly property var sample: DebugMonitor.sample
        readonly property var gpus: sample?.gpus ?? []
        readonly property int processLimit: 5
        // Give the layer surface room for wrapped sensor readings and the busiest processes
        // up front. Changing numbers then only repaints the card instead of resizing a window.
        readonly property int reservedLines: 8 + 2 * Math.max(1, gpus.length) + processLimit
        screen: modelData
        visible: DebugMonitor.collecting
        anchors { top: true; right: true }
        margins { top: 10; right: 10 }
        implicitWidth: Math.min(380, modelData.width - 20)
        implicitHeight: Math.min(modelData.height - 20, 20 + Math.max(content.implicitHeight, reservedLines * (metrics.height + content.spacing)))
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        WlrLayershell.namespace: "quickshell:debugMonitor"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        FontMetrics { id: metrics; font.family: Appearance.font.family.monospace; font.pixelSize: Appearance.font.pixelSize.smaller }
        Rectangle {
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: Math.min(panel.height, content.implicitHeight + 20)
            radius: Appearance.rounding.small
            color: Appearance.colors.colLayer1Base
            border.color: Appearance.colors.colOutlineVariant
            clip: true
            ColumnLayout {
                id: content
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 4
                component Reading: Text {
                    Layout.fillWidth: true
                    visible: !panel.sample?.unavailable
                    font.family: Appearance.font.family.monospace
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colOnLayer1
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
                DebugReadings {
                    Layout.fillWidth: true
                    screens: [panel.modelData]
                    overlay: true
                }
                Reading { Layout.topMargin: 3; text: Translation.tr("Velora processes"); font.bold: true }
                DebugProcessList {
                    Layout.fillWidth: true
                    visible: !panel.sample?.unavailable
                    rows: panel.sample?.processes ?? []
                    limit: panel.processLimit
                }
                Reading { visible: !!panel.sample?.unavailable; text: DebugMonitor.statusText }
            }
        }
    }
}
