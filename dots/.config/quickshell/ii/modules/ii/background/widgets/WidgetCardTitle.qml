import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

ScalableText {
    required property var card
    Layout.fillWidth: true
    elide: Text.ElideRight
    font.pixelSize: card.px(Appearance.font.pixelSize.normal)

    font.weight: Font.DemiBold
    color: card.colOnCard
}
