import QtQuick
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.widgetCanvas
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "clock"

    // The lock screen has its own clock (modules/ii/lock/LockClock.qml), which glides in from where this one is
    readonly property string clockStyle: root.configEntry.style
    readonly property bool shouldShow: !root.configEntry.showOnlyWhenLocked
    property bool wallpaperSafetyTriggered: false
    property string screenName: ""
    needsColText: root.transparentCard || (!root.illustrated && root.clockStyle === "digital")
    visibleWhenLocked: false

    function publishPosition() {
        if (GlobalStates.screenLocked || root.screenName.length === 0) return;
        const topLeft = root.mapToItem(null, 0, 0);
        LockLayout.setDesktopClock(root.screenName, { "x": topLeft.x, "y": topLeft.y, "width": root.placedWidth, "height": root.placedHeight, "visible": root.shouldShow });
    }
    onXChanged: root.publishPosition()
    onYChanged: root.publishPosition()
    onWidthChanged: root.publishPosition()
    onHeightChanged: root.publishPosition()
    onScreenNameChanged: root.publishPosition()
    onInstanceScaleChanged: root.publishPosition()

    property var textHorizontalAlignment: {
        if (!root.configEntry.digital.adaptiveAlignment || root.configEntry.digital.vertical)
            return Text.AlignHCenter;
        if (root.x < root.scaledScreenWidth / 3)
            return Text.AlignLeft;
        if (root.x > root.scaledScreenWidth * 2 / 3)
            return Text.AlignRight;
        return Text.AlignHCenter;
    }

    Rectangle {
        anchors.fill: parent
        visible: root.shouldShow && root.illustrated
        color: root.illustrationBackground
        radius: root.illustrationRadius
        border.width: root.outlined ? 1 : 0
        border.color: root.illustrationAccent
    }
    Column {
        id: contentColumn
        anchors.centerIn: parent
        spacing: root.px(10)
        scale: Math.max(0, Math.min(1, (root.width - (root.illustrated ? root.px(24) : 0)) / Math.max(1, implicitWidth),
            (root.height - (root.illustrated ? root.px(14) : 0)) / Math.max(1, implicitHeight)))

        FadeLoader {
            id: cookieClockLoader
            anchors.horizontalCenter: parent.horizontalCenter
            shown: root.clockStyle === "cookie" && (root.shouldShow)
            fade: false
            sourceComponent: Column {
                spacing: root.px(10)
                CookieClock {
                    anchors.horizontalCenter: parent.horizontalCenter
                    instanceUid: root.instanceUid
                    implicitSize: root.illustrated ? root.px(230) : root.width - root.px(24)
                    options: root.configEntry.cookie
                    colors: root.widgetColors
                    desktopDial: true
                    colBackground: root.illustrated || root.transparentCard ? root.illustrationBackground : root.illustrationPaper
                    colOnBackground: root.illustrationInk
                    colBackgroundInfo: Appearance.m3colors.contrastingInk(root.transparentCard ? root.inkSurface : colBackground, root.widgetColors.colOnSurface)
                    colHourHand: Appearance.m3colors.contrastingInk(root.transparentCard ? root.inkSurface : colBackground, root.illustrationAccent)
                    colMinuteHand: colBackgroundInfo
                    colSecondHand: colHourHand
                    preview: root.preview
                    updatesPaused: root.updatesPaused
                }
                FadeLoader {
                    anchors.horizontalCenter: parent.horizontalCenter
                    shown: root.configEntry.quote.enable && root.configEntry.quote.text !== ""
                    sourceComponent: CookieQuote {
                        quoteText: root.configEntry.quote.text
                        colors: root.widgetColors
                        backgroundColor: root.illustrationPaper
                        textColor: root.illustrationInk
                        fontScale: root.instanceScale
                    }
                }
            }
        }

        FadeLoader {
            id: digitalClockLoader
            anchors.horizontalCenter: parent.horizontalCenter
            shown: root.clockStyle === "digital" && (root.shouldShow)
            fade: false
            sourceComponent: Row {
                spacing: root.illustrated ? root.px(12) : 0
                ScalableSymbol {
                    visible: root.illustrated
                    anchors.verticalCenter: parent.verticalCenter
                    text: "schedule"
                    iconSize: root.px(Math.min(44, root.configEntry.digital.font.size))
                    color: root.illustrationInk
                }
                DigitalClock {
                    options: root.configEntry
                    fontScale: root.instanceScale
                    colText: root.illustrated ? root.illustrationInk : root.colText
                    textHorizontalAlignment: root.textHorizontalAlignment
                }
            }
        }
        StatusRow {
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    component StatusRow: Item {
        id: statusText
        visible: statusTextBg.visible
        implicitHeight: statusTextBg.implicitHeight
        implicitWidth: statusTextBg.implicitWidth
        StyledRectangularShadow {
            target: statusTextBg
            visible: statusTextBg.visible && root.clockStyle === "cookie"
            opacity: statusTextBg.opacity
        }
        Rectangle {
            id: statusTextBg
            anchors.centerIn: parent
            clip: true
            opacity: (safetyStatusText.shown || lockStatusText.shown) ? 1 : 0
            visible: opacity > 0
            implicitHeight: statusTextRow.implicitHeight + root.px(10)
            implicitWidth: statusTextRow.implicitWidth + root.px(10)
            radius: root.px(Appearance.rounding.small)
            color: ColorUtils.transparentize(root.widgetColors.colSecondaryContainer, root.clockStyle === "cookie" ? 0 : 1)

            Behavior on implicitWidth {
                animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
            }
            Behavior on implicitHeight {
                animation: Appearance.animation.elementResize.numberAnimation.createObject(this)
            }
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }

            RowLayout {
                id: statusTextRow
                anchors.centerIn: parent
                spacing: root.px(14)
                Item {
                    Layout.fillWidth: root.textHorizontalAlignment !== Text.AlignLeft
                    implicitWidth: 1
                }
                ClockStatusText {
                    id: safetyStatusText
                    shown: root.wallpaperSafetyTriggered
                    statusIcon: "hide_image"
                    statusText: Translation.tr("Wallpaper safety enforced")
                }
                ClockStatusText {
                    id: lockStatusText
                    shown: GlobalStates.screenLocked && Config.options.lock.showLockedText
                    statusIcon: "lock"
                    statusText: Translation.tr("Locked")
                }
                Item {
                    Layout.fillWidth: root.textHorizontalAlignment !== Text.AlignRight
                    implicitWidth: 1
                }
            }
        }
    }

    component ClockStatusText: Row {
        id: statusTextRow
        property alias statusIcon: statusIconWidget.text
        property alias statusText: statusTextWidget.text
        property bool shown: true
        property color textColor: root.clockStyle === "cookie" ? root.widgetColors.colOnSecondaryContainer : root.colText
        opacity: shown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        spacing: root.px(4)
        ScalableSymbol {
            id: statusIconWidget
            anchors.verticalCenter: statusTextRow.verticalCenter
            iconSize: root.px(Appearance.font.pixelSize.huge)
            color: statusTextRow.textColor
            style: Text.Raised
            styleColor: root.widgetColors.colShadow
        }
        ClockText {
            id: statusTextWidget
            color: statusTextRow.textColor
            horizontalAlignment: root.textHorizontalAlignment
            anchors.verticalCenter: statusTextRow.verticalCenter
            font {
                pixelSize: root.px(Appearance.font.pixelSize.large)
                weight: Font.Normal
            }
            style: Text.Raised
            styleColor: root.widgetColors.colShadow
        }
    }
}
