import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

/**
 * CPU, memory, swap, temperature, disk and network at a glance.
 * Shared readings are sampled only for active consumers.
 */
DesktopWidgetCard {
    id: root
    configEntryName: "systemMonitor"

    readonly property var options: root.configEntry
    readonly property bool compactCpu: DesktopWidgets.compactCpu(options)
    property UsageSubscription resources: UsageSubscription {
        service: ResourceUsage
        active: root.updatesActive && (root.options.showCpu || root.options.showMemory || root.options.showSwap)
    }
    property UsageSubscription network: UsageSubscription {
        service: NetworkSpeed
        active: root.updatesActive && root.options.showNetwork
    }
    property UsageSubscription disk: UsageSubscription {
        service: DesktopSensors
        counter: "diskUsers"
        active: root.updatesActive && root.options.showDisk
    }
    property UsageSubscription sensor: UsageSubscription {
        service: DesktopSensors
        counter: "temperatureUsers"
        active: root.updatesActive && root.options.showTemperature
    }
    readonly property real temperature: root.preview ? 42 : DesktopSensors.temperature
    readonly property real diskUsed: root.preview ? 186 * 1024 ** 3 : DesktopSensors.diskUsed
    readonly property real diskSize: root.preview ? 512 * 1024 ** 3 : DesktopSensors.diskSize
    readonly property real rxSpeed: root.preview ? 352 * 1024 : NetworkSpeed.downloadRate
    readonly property real txSpeed: root.preview ? 18 * 1024 : NetworkSpeed.uploadRate

    function formatBytes(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"];
        let value = bytes;
        let unit = 0;
        while (value >= 1024 && unit < units.length - 1) {
            value /= 1024;
            unit++;
        }
        return `${value >= 100 || unit === 0 ? Math.round(value) : value.toFixed(1)} ${units[unit]}`;
    }

    // One reading: icon, name, value and a bar or graph
    component Meter: ColumnLayout {
        id: meter
        property string icon
        property string label
        property string valueText
        property real fraction: 0
        property list<real> history: []
        property bool graph: false
        property bool warning: fraction > 0.9
        Layout.fillWidth: true
        spacing: root.px(6)

        RowLayout {
            Layout.fillWidth: true
            spacing: root.px(8)
            ScalableSymbol {
                text: meter.icon
                iconSize: root.px(18)
                fill: 1
                color: meter.warning ? root.widgetColors.colError : root.colOnCardVariant
            }
            ScalableText {
                Layout.fillWidth: true
                text: meter.label
                elide: Text.ElideRight
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: root.colOnCard
            }
            ScalableText {
                text: meter.valueText
                font.family: Appearance.font.family.numbers
                font.variableAxes: Appearance.font.variableAxes.numbers
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: meter.warning ? root.widgetColors.colError : root.colOnCard
            }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: root.px(meter.graph ? 34 : 6)

            Rectangle { // Bar
                visible: !meter.graph
                anchors.fill: parent
                radius: height / 2
                color: root.colLayer
                Rectangle {
                    width: parent.width * Math.min(1, Math.max(0, meter.fraction))
                    height: parent.height
                    radius: height / 2
                    color: meter.warning ? root.widgetColors.colError : root.colAccent
                    Behavior on width {
                        animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
                    }
                }
            }
            Rectangle { // Graph
                visible: meter.graph
                anchors.fill: parent
                radius: Appearance.rounding.verysmall
                color: root.colLayer
                clip: true
                Graph {
                    anchors.fill: parent
                    values: meter.history
                    points: root.preview ? meter.history.length : Config.options.resources.historyLength
                    alignment: Graph.Alignment.Right
                    color: meter.warning ? root.widgetColors.colError : root.colAccent
                    fillOpacity: 0.3
                }
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(12)

        RowLayout {
            visible: !root.compactCpu
            Layout.fillWidth: true
            spacing: root.px(8)
            ScalableSymbol {
                text: "monitor_heart"
                iconSize: root.px(22)
                fill: 1
                color: root.colAccent
            }
            ScalableText {
                Layout.fillWidth: true
                text: Translation.tr("System")
                font.pixelSize: root.px(Appearance.font.pixelSize.normal)
                font.weight: Font.DemiBold
                color: root.colOnCard
            }
            ScalableText {
                visible: root.options.showTemperature
                text: root.temperature >= 0 ? `${Math.round(root.temperature)}°C` : "—"
                font.family: Appearance.font.family.numbers
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: root.temperature >= 85 ? root.widgetColors.colError : root.colOnCardVariant
            }
        }

        RowLayout {
            visible: root.compactCpu
            Layout.fillWidth: true
            spacing: root.px(16)
            Column {
                Layout.fillWidth: true
                ScalableText { text: Translation.tr("CPU"); font.pixelSize: root.px(Appearance.font.pixelSize.small); color: root.colOnCardVariant }
                ScalableText {
                    objectName: "desktopCpuPercent"
                    text: (root.preview ? 32 : Math.round(ResourceUsage.cpuUsage * 100)) + "%"
                    font.pixelSize: root.px(27)
                    color: root.colOnCard
                }
            }
            Row {
                objectName: "desktopCpuBars"
                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                Layout.preferredHeight: root.px(46)
                Layout.preferredWidth: 14 * root.px(6) + 13 * spacing
                spacing: root.px(3)
                Repeater {
                    model: root.compactCpu ? 14 : 0
                    delegate: Rectangle {
                        required property int index
                        readonly property var history: root.preview ? DesktopWidgetStyle.sampleCpuHistory : ResourceUsage.cpuUsageHistory
                        width: root.px(6); radius: root.px(3); anchors.bottom: parent.bottom
                        height: Math.max(root.px(3), Math.round((history[history.length - 14 + index] ?? 0) * parent.height))
                        color: root.colOnCard
                    }
                }
            }
        }
        Meter {
            visible: root.options.showCpu && !root.compactCpu
            icon: "memory"
            label: Translation.tr("CPU")
            fraction: root.preview ? 0.32 : ResourceUsage.cpuUsage
            valueText: `${Math.round(fraction * 100)}%`
            history: root.preview ? DesktopWidgetStyle.sampleCpuHistory : ResourceUsage.cpuUsageHistory
            graph: root.options.showGraphs
        }
        Meter {
            visible: root.options.showMemory
            icon: "memory_alt"
            label: Translation.tr("Memory")
            fraction: root.preview ? 0.375 : ResourceUsage.memoryUsedPercentage
            valueText: root.preview ? `${root.formatBytes(6 * 1024 ** 3)} / ${root.formatBytes(16 * 1024 ** 3)}`
                : `${root.formatBytes(ResourceUsage.memoryUsed * 1024)} / ${root.formatBytes(ResourceUsage.memoryTotal * 1024)}`
            history: root.preview ? [0.35, 0.36, 0.36, 0.37, 0.37, 0.38, 0.37, 0.37, 0.375] : ResourceUsage.memoryUsageHistory
            graph: root.options.showGraphs
        }
        Meter {
            visible: root.options.showSwap
            icon: "swap_horiz"
            label: Translation.tr("Swap")
            fraction: root.preview ? 0.03 : ResourceUsage.swapTotal > 1 ? ResourceUsage.swapUsedPercentage : 0
            valueText: root.preview || ResourceUsage.swapTotal > 1 ? `${Math.round(fraction * 100)}%` : "—"
        }
        Meter {
            visible: root.options.showTemperature
            icon: "thermostat"
            label: Translation.tr("CPU temperature")
            fraction: root.temperature / 100
            warning: root.temperature >= 85
            valueText: root.temperature >= 0 ? `${Math.round(root.temperature)}°C` : "—"
        }
        Meter {
            visible: root.options.showDisk
            icon: "hard_drive"
            label: Translation.tr("Disk")
            fraction: root.diskSize > 1 ? root.diskUsed / root.diskSize : 0
            valueText: root.diskSize > 1 ? `${root.formatBytes(root.diskUsed)} / ${root.formatBytes(root.diskSize)}` : "—"
        }
        RowLayout { // Network
            visible: root.options.showNetwork
            Layout.fillWidth: true
            spacing: root.px(8)
            ScalableSymbol {
                text: "network_check"
                iconSize: root.px(18)
                fill: 1
                color: root.colOnCardVariant
            }
            ScalableText {
                Layout.fillWidth: true
                text: Translation.tr("Network")
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: root.colOnCard
            }
            ScalableSymbol {
                text: "arrow_downward"
                iconSize: root.px(16)
                color: root.colAccent
            }
            ScalableText {
                text: `${root.formatBytes(root.rxSpeed)}/s`
                font.family: Appearance.font.family.numbers
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: root.colOnCard
            }
            ScalableSymbol {
                text: "arrow_upward"
                iconSize: root.px(16)
                color: root.colAccent
            }
            ScalableText {
                text: `${root.formatBytes(root.txSpeed)}/s`
                font.family: Appearance.font.family.numbers
                font.pixelSize: root.px(Appearance.font.pixelSize.small)
                color: root.colOnCard
            }
        }
    }
}
