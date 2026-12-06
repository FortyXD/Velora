pragma ComponentBehavior: Bound

import qs.services
import qs.modules.common
import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: clockColumn
    property real fontScale: 1
    property int textRenderType: Text.CurveRendering
    spacing: Math.round(4 * fontScale)

    property var options: Config.options.background.widgets.clock
    property bool isVertical: clockColumn.options.digital.vertical
    property color colText: Appearance.colors.colOnSecondaryContainer
    property var textHorizontalAlignment: Text.AlignHCenter

    // Time
    ClockText {
        renderType: clockColumn.textRenderType
        id: timeTextTop
        animateChange: clockColumn.options.digital.animateChange
        text: clockColumn.isVertical ? DateTime.time.split(":")[0].padStart(2, "0") : DateTime.time
        color: clockColumn.colText
        horizontalAlignment: Text.AlignHCenter
        font {
            pixelSize: Math.round(clockColumn.options.digital.font.size * clockColumn.fontScale)
            weight: clockColumn.options.digital.font.weight
            family: clockColumn.options.digital.font.family
            variableAxes: ({
                    "wdth": clockColumn.options.digital.font.width,
                    "ROND": clockColumn.options.digital.font.roundness
                })
        }
    }

    Loader {
        Layout.topMargin: Math.round(-40 * clockColumn.fontScale)
        Layout.fillWidth: true
        active: clockColumn.isVertical
        visible: active
        sourceComponent: ClockText {
            renderType: clockColumn.textRenderType
            id: timeTextBottom
            animateChange: clockColumn.options.digital.animateChange
            text: DateTime.time.split(":")[1].split(" ")[0].padStart(2, "0")
            color: clockColumn.colText
            horizontalAlignment: clockColumn.textHorizontalAlignment
            font {
                pixelSize: timeTextTop.font.pixelSize
                weight: timeTextTop.font.weight
                family: timeTextTop.font.family
                variableAxes: timeTextTop.font.variableAxes
            }
        }
    }

    // Date
    ClockText {
        renderType: clockColumn.textRenderType
        visible: clockColumn.options.digital.showDate
        animateChange: clockColumn.options.digital.animateChange
        Layout.topMargin: Math.round(-20 * clockColumn.fontScale)
        font.pixelSize: Math.round(20 * clockColumn.fontScale)
        Layout.fillWidth: true
        text: DateTime.longDate
        color: clockColumn.colText
        horizontalAlignment: clockColumn.textHorizontalAlignment
    }

    // Quote
    ClockText {
        renderType: clockColumn.textRenderType
        visible: clockColumn.options.quote.enable && clockColumn.options.quote.text.length > 0
        font.pixelSize: Math.round(Appearance.font.pixelSize.normal * clockColumn.fontScale)
        text: clockColumn.options.quote.text
        animateChange: false
        color: clockColumn.colText
        horizontalAlignment: clockColumn.textHorizontalAlignment
    }
}
