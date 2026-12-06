import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

/**
 * The weather on a card: now, where, and the next hours. Click to refresh.
 */
DesktopWidgetCard {
    id: root
    property UsageSubscription subscription: UsageSubscription { service: Weather; counter: "desktopUsers"; active: root.updatesActive }
    configEntryName: "weather"

    onClicked: Weather.refresh()

    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(12)

        RowLayout {
            Layout.fillWidth: true
            spacing: root.px(12)
            ScalableSymbol {
                text: root.preview ? "partly_cloudy_day" : Weather.hasData
                    ? (Icons.getWeatherIcon(Weather.data.wCode, Weather.data.night) ?? "cloud")
                    : (Weather.status === "error" ? "cloud_off" : "cloud_sync")
                iconSize: root.px(56)
                fill: 1
                color: root.colAccent
            }
            ColumnLayout {
                spacing: root.px(-2)
                ScalableText {
                    text: root.preview ? "18°" : Weather.data.tempShort
                    font.pixelSize: root.px(44)
                    font.family: Appearance.font.family.expressive
                    font.weight: Font.Medium
                    color: root.colOnCard
                }
                ScalableText {
                    Layout.maximumWidth: root.px(200)
                    elide: Text.ElideRight
                    text: root.preview ? Translation.tr("Partly cloudy") : Weather.hasData ? [Weather.data.description, Weather.place.name].filter(s => s.length > 0).join(" • ")
                        : Weather.status === "error" ? Weather.error : Translation.tr("Getting the weather…")
                    font.pixelSize: root.px(Appearance.font.pixelSize.small)
                    color: root.colOnCardVariant
                }
            }
        }

        WeatherHours {
            id: hours
            fontScale: root.instanceScale
            iconSize: root.px(22)
            cellWidth: root.px(44)
            visible: hourly.length > 0
            step: root.preview ? 1 : 2
            hourly: root.preview ? [
                {time:"10:00", code:"116", temp:"18°"}, {time:"12:00", code:"113", temp:"21°"},
                {time:"14:00", code:"113", temp:"23°"}, {time:"16:00", code:"116", temp:"22°"},
                {time:"18:00", code:"119", temp:"19°"}, {time:"20:00", code:"119", temp:"17°"}
            ] : Weather.hourly
            count: 6
            colText: root.colOnCard
            colSubtext: root.colOnCardVariant
        }
    }
}
