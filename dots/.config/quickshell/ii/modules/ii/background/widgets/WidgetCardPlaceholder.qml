import QtQuick
import qs.modules.common
import qs.modules.common.widgets

Column {
    id: root
    required property var card
    required property string symbol
    required property string text
    anchors.centerIn: parent
    width: parent.width - card.px(16)
    spacing: card.illustrated ? card.px(6) : 0

    ScalableSymbol {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: root.card.illustrated
        iconSize: root.card.px(28)
        color: root.card.illustrationAccent
        text: root.symbol
    }
    ScalableText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        font.pixelSize: root.card.px(Appearance.font.pixelSize.small)
        color: root.card.colOnCardVariant
        text: root.text
    }
}
