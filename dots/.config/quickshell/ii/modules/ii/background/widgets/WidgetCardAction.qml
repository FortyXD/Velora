import QtQuick
import qs.modules.common
import qs.modules.common.widgets

RippleButton {
    id: root
    required property string buttonIcon
    required property string label
    required property var card
    implicitWidth: card.px(32)
    implicitHeight: implicitWidth
    buttonRadius: Appearance.rounding.full
    colBackgroundHover: card.colLayer
    colRipple: card.colLayer
    Accessible.name: label
    contentItem: ScalableSymbol {
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        iconSize: root.card.px(19)

        text: root.buttonIcon
        color: root.card.colOnCard
    }
    StyledToolTip { text: root.label }
}
