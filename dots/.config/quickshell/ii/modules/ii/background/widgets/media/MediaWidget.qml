import QtQuick
import QtQuick.Layouts
import Quickshell.Services.Mpris
import qs
import qs.services
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.mediaControls

/**
 * The active media player on the desktop, using the same player card as the media popup.
 */
AbstractBackgroundWidget {
    id: root
    configEntryName: "media"

    readonly property MprisPlayer player: preview ? null : MprisController.activePlayer
    readonly property bool hideWhenIdle: root.configEntry.hideWhenIdle
    readonly property bool hidden: !preview && root.hideWhenIdle && root.player === null

    opacity: (GlobalStates.screenLocked || root.hidden) ? 0 : root.presentationOpacity

    Loader {
        anchors.fill: parent
        active: !root.illustrated && root.player !== null
        sourceComponent: PlayerControl {
            player: root.player
            radius: root.illustrationRadius
            contentScale: root.instanceScale
            backgroundInset: 0
            artDominantColor: root.illustrationAccent
            backgroundColor: root.illustrationBackground
            showBackgroundArt: false
        }
    }

    // Placeholder when nothing is playing and the widget stays visible
    Rectangle {
        visible: !root.illustrated && root.player === null
        anchors.fill: parent
        radius: root.illustrationRadius
        color: root.illustrationBackground

        RowLayout {
            anchors.centerIn: parent
            spacing: root.px(12)
            MaterialShapeWrappedMaterialSymbol {
                shape: MaterialShape.Shape.Cookie7Sided
                text: "music_off"
                iconSize: root.px(26)
                padding: root.px(12)
                color: root.illustrationPaper
                colSymbol: root.illustrationInk
            }
            ColumnLayout {
                spacing: root.px(2)
                ScalableText {
                    text: Translation.tr("Nothing playing")
                    font.pixelSize: root.px(Appearance.font.pixelSize.normal)
                    font.weight: Font.Medium
                    color: root.illustrationInk
                }
                ScalableText {
                    text: Translation.tr("Start music or a video to control it here")
                    font.pixelSize: root.px(Appearance.font.pixelSize.smaller)
                    color: root.illustrationInk
                }
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.illustrated
        sourceComponent: Rectangle {
            radius: root.illustrationRadius; color: root.illustrationBackground
            border.width: root.outlined ? 1 : 0; border.color: root.illustrationAccent
            CachedWebImage {
                id: cover
                sourceUrl: root.player?.trackArtUrl ?? ""
                cacheDirectory: Directories.coverArt
            }
            RowLayout {
                anchors.fill: parent; anchors.margins: root.px(16); spacing: root.px(12)
                Rectangle {
                    implicitWidth: root.px(62); implicitHeight: root.px(62); radius: root.px(8); color: root.illustrationPaper
                    ScalableSymbol { anchors.centerIn: parent; text: "album"; fill: 1; iconSize: root.px(44); color: root.illustrationInk }
                    Image {
                        anchors.fill: parent
                        source: /^file:\/\//.test(root.player?.trackArtUrl ?? "") ? root.player.trackArtUrl : cover.fileUrl
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        mipmap: true
                        sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: root.px(3)
                    ScalableText {
                        Layout.fillWidth: true; elide: Text.ElideRight; textFormat: Text.PlainText
                        text: root.player?.trackTitle || Translation.tr("Nothing playing")
                        font.pixelSize: root.px(Appearance.font.pixelSize.small)
                        color: root.illustrationInk; font.weight: Font.DemiBold
                    }
                    Row {
                        spacing: root.px(4)
                        Repeater {
                            model: ["skip_previous", root.player?.isPlaying ? "pause" : "play_arrow", "skip_next"]
                            delegate: RippleButton {
                                id: transport
                                required property int index
                                required property string modelData
                                implicitWidth: root.px(32); implicitHeight: root.px(32); buttonRadius: root.px(16)
                                enabled: !!root.player && (index === 0 ? root.player.canGoPrevious : index === 2 ? root.player.canGoNext : root.player.canTogglePlaying)
                                Accessible.name: index === 0 ? Translation.tr("Previous") : index === 2 ? Translation.tr("Next") : root.player?.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                                colBackgroundHover: root.illustrationPaper
                                contentItem: ScalableSymbol { text: transport.modelData; fill: 1; color: root.illustrationInk; iconSize: root.px(19); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                                onClicked: if (index === 0) root.player.previous(); else if (index === 2) root.player.next(); else root.player.togglePlaying()
                            }
                        }
                    }
                }
            }
        }
    }
}
