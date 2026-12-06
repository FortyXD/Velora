import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root
    property UsageSubscription subscription: UsageSubscription { service: Weather; counter: "desktopUsers"; active: root.updatesActive }

    configEntryName: "weather"

    readonly property string temperatureText: preview ? "18°" : Weather.data.tempShort
    readonly property string conditionIcon: preview ? "partly_cloudy_day" : Weather.hasData
        ? (Icons.getWeatherIcon(Weather.data.wCode, Weather.data.night) ?? "cloud")
        : (Weather.status === "error" ? "cloud_off" : "cloud_sync")

    onClicked: Weather.refresh()

    StyledDropShadow {
        target: background
        visible: !root.illustrated && !root.transparentCard
    }

    Rectangle {
        id: background
        anchors.fill: parent
        color: root.illustrationBackground
        radius: !root.illustrated && root.configEntry.appearance?.corners === "auto" ? height / 2 : root.illustrationRadius
        border.width: root.outlined ? 1 : 0
        border.color: root.illustrationAccent
        Row {
            id: weatherRow
            visible: root.illustrated
            anchors.centerIn: parent
            spacing: root.px(12)
            scale: Math.min(1, (root.width - root.px(24)) / Math.max(1, implicitWidth))
            ScalableSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: root.conditionIcon
                iconSize: root.px(56); fill: 1; color: root.illustrationInk
            }
            ScalableText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.temperatureText
                font.pixelSize: root.px(48); font.weight: Font.Medium; color: root.illustrationInk
            }
        }
    }
    Item {
        visible: !root.illustrated
        anchors.fill: parent

        ScalableText {
            font {
                pixelSize: root.px(80)
                family: Appearance.font.family.expressive
                weight: Font.Medium
            }
            color: Appearance.m3colors.contrastingInk(root.inkSurface, root.illustrationAccent)
            text: root.temperatureText
            anchors {
                right: parent.right
                top: parent.top
                rightMargin: root.px(16)
                topMargin: root.px(20)
            }
        }

        ScalableSymbol {
            iconSize: root.px(80)
            color: root.illustrationInk
            text: root.conditionIcon
            anchors {
                left: parent.left
                bottom: parent.bottom

                leftMargin: root.px(16)
                bottomMargin: root.px(20)
            }
        }
    }
}
