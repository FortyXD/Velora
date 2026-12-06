import QtQuick
import qs
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

AbstractBackgroundWidget {
    id: root

    default property alias cardData: contentArea.data
    property real padding: px(18)

    readonly property color colOnCard: root.illustrated || root.transparentCard ? root.illustrationInk
        : Appearance.m3colors.contrastingInk(root.inkSurface, root.widgetColors.colOnSurface)
    readonly property color colOnCardVariant: root.transparentCard ? ColorUtils.transparentize(root.illustrationInk, 0.2)
        : root.illustrated ? ColorUtils.mix(root.illustrationInk, root.illustrationBackground, 0.78)
        : Appearance.m3colors.contrastingInk(root.inkSurface, root.widgetColors.colOnSurfaceVariant)
    readonly property color colAccent: root.illustrated || root.transparentCard ? root.illustrationInk : root.illustrationAccent
    readonly property color colOnAccent: root.illustrated && !root.transparentCard ? root.illustrationBackground
        : Appearance.m3colors.contrastingInk(root.colAccent, root.widgetColors.colOnPrimary)
    readonly property color colLayer: root.illustrationPaper

    StyledDropShadow {
        target: cardBackground
        visible: !root.transparentCard && !root.illustrated
    }

    Rectangle {
        id: cardBackground
        anchors.fill: parent
        radius: root.illustrationRadius
        border.width: root.outlined ? 1 : 0
        border.color: root.illustrationAccent
        color: root.illustrationBackground
        Behavior on color {
            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
        }

        Item {
            id: contentArea
            anchors {
                fill: parent
                margins: root.padding
            }
        }
    }
}
