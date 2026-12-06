import qs.modules.common
import qs.modules.common.widgets
import QtQuick
import Qt5Compat.GraphicalEffects


Item {
    id: root

    property var colors: Appearance.colors
    property color backgroundColor: colors.colSecondaryContainer
    property color textColor: colors.colOnSecondaryContainer
    property real fontScale: 1
    function px(value) { return Math.round(value * fontScale); }
    property string quoteText: Config.options.background.widgets.clock.quote.text

    implicitWidth: quoteBox.implicitWidth
    implicitHeight: quoteBox.implicitHeight

    DropShadow {
        source: quoteBox 
        anchors.fill: quoteBox
        horizontalOffset: 0
        verticalOffset: 2
        radius: 12
        samples: radius * 2 + 1
        color: root.colors.colShadow
        transparentBorder: true
    }
    
    Rectangle {
        id: quoteBox

        implicitWidth: quoteRow.implicitWidth + root.px(16)
        implicitHeight: quoteRow.implicitHeight + root.px(8)
        radius: root.px(Appearance.rounding.small)
        color: root.backgroundColor

        Row {
            id: quoteRow
            anchors.centerIn: parent
            spacing: root.px(4)
            
            ScalableSymbol {
                id: quoteIcon
                anchors.top: parent.top
                iconSize: root.px(Appearance.font.pixelSize.huge)
                text: "format_quote"
                color: root.textColor
            }
            ScalableText {
                id: quoteStyledText
                horizontalAlignment: Text.AlignLeft
                text: root.quoteText
                color: root.textColor
                font {
                    family: Appearance.font.family.reading
                    pixelSize: root.px(Appearance.font.pixelSize.large)
                    weight: Font.Normal
                }
            }
        }
    }
}
