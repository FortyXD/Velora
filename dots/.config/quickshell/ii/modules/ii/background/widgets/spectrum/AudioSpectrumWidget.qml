pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

DesktopWidgetCard {
    id: root
    configEntryName: "audioSpectrum"
    property UsageSubscription subscription: UsageSubscription {
        service: AudioSpectrum
        active: root.updatesActive && root.visible
    }

    component FrequencyLabel: ScalableText {
        color: root.colOnCardVariant
        font.pixelSize: root.px(Appearance.font.pixelSize.smaller)
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(5)
        RowLayout {
            spacing: root.px(7)
            ScalableSymbol {
                text: "graphic_eq"
                color: root.colAccent
                iconSize: root.px(18)
            }
            WidgetCardTitle { card: root; text: Translation.tr("Audio spectrum") }
        }
        SpectrumPlot {
            objectName: "desktopSpectrumPlot"
            Layout.fillWidth: true
            Layout.fillHeight: true
            ink: root.colAccent
            lineWidth: Math.max(1.5, 2.2 * root.instanceScale)
            bands: root.preview ? DesktopWidgetStyle.sampleSpectrum : root.subscription.active ? AudioSpectrum.bands : []
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: low.implicitHeight
            FrequencyLabel { id: low; anchors.left: parent.left; text: Translation.tr("%1 Hz").arg(50) }
            FrequencyLabel {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: parent.width * (Math.log(1000 / 50) / Math.log(16000 / 50) - 0.5)
                text: Translation.tr("%1 kHz").arg(1)
            }
            FrequencyLabel { anchors.right: parent.right; text: Translation.tr("%1 kHz").arg(16) }
        }
    }
}
