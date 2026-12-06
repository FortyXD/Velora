import QtQuick
import qs.services
import qs.modules.common

/**
 * The next few hours of Weather.hourly in a row: time, icon, temperature.
 */
Row {
    id: root
    property int count: 6
    property int step: 2 // Every other hour fits more of the day
    property var hourly: Weather.hourly
    property color colText: Appearance.colors.colOnLayer1
    property color colSubtext: Appearance.colors.colSubtext
    property real iconSize: 22
    property real cellWidth: 44
    property real fontScale: 1
    spacing: 0

    Repeater {
        model: root.hourly.filter((hour, index) => index % root.step === 0).slice(0, root.count)
        delegate: Column {
            id: hourColumn
            required property var modelData
            width: root.cellWidth
            spacing: Math.round(2 * root.fontScale)
            ScalableText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: hourColumn.modelData.time
                font.pixelSize: Math.round(Appearance.font.pixelSize.smaller * root.fontScale)
                color: root.colSubtext
            }
            ScalableSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                text: Icons.getWeatherIcon(hourColumn.modelData.code, hourColumn.modelData.night) ?? "cloud"
                iconSize: root.iconSize
                fill: 1
                color: root.colText
            }
            ScalableText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: hourColumn.modelData.temp
                font.pixelSize: Math.round(Appearance.font.pixelSize.small * root.fontScale)
                font.weight: Font.Medium
                color: root.colText
            }
        }
    }
}
