pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import "../../../../settings" as Settings

DesktopWidgetCard {
    id: root
    configEntryName: "favorites"
    readonly property bool wantsKeyboard: widgetActive && !preview && (choose.hovered || addFirst.hovered || picker.visible)
    onWantsKeyboardChanged: GlobalStates.desktopWidgetEditing = wantsKeyboard
    onWidgetActiveChanged: if (!widgetActive) picker.close()
    Component.onDestruction: if (wantsKeyboard) GlobalStates.desktopWidgetEditing = false
    readonly property var apps: {
        if (preview) return [{name: Translation.tr("Files"), symbol: "folder"},
            {name: Translation.tr("Web browser"), symbol: "language"},
            {name: Translation.tr("Terminal"), symbol: "terminal"},
            {name: Translation.tr("Calendar"), symbol: "calendar_month"}];
        if (!widgetActive) return [];
        const byId = new Map(DesktopEntries.applications.values.map(app => [app.id, app]));
        return Config.options.launcher.pinnedApps.map(id => byId.get(id)).filter(app => !!app);
    }
    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(6)
        RowLayout {
            Layout.fillWidth: true
            WidgetCardTitle { card: root; text: Translation.tr("Favorite applications") }
            WidgetCardAction {
                id: choose
                objectName: "chooseFavoriteApps"
                card: root
                buttonIcon: "add"
                label: Translation.tr("Choose applications")
                enabled: root.widgetActive && !root.preview
                onClicked: picker.open()
            }
        }
        GridView {
            id: grid
            objectName: "favoriteApplications"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            cellWidth: width / Math.max(1, Math.floor(width / root.px(root.illustrated ? 62 : 78)))
            cellHeight: root.px(root.illustrated ? 86 : 68)
            model: root.apps
            boundsBehavior: Flickable.StopAtBounds
            QQC.ScrollBar.vertical: QQC.ScrollBar {}
            delegate: RippleButton {
                id: button
                required property int index
                required property var modelData
                width: grid.cellWidth
                height: grid.cellHeight
                padding: root.px(3)
                enabled: !root.preview
                opacity: 1
                Accessible.name: modelData.name
                colBackgroundHover: root.colLayer
                onClicked: modelData.execute()
                contentItem: Item {
                    Rectangle {
                        id: tile
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: root.px(root.illustrated ? 45 : 30)
                        height: width
                        radius: Math.min(width / 2, root.illustrationRadius * 0.7)
                        color: root.illustrated ? root.illustrationPaper : "transparent"
                        Image {
                            id: appIcon
                            anchors.centerIn: parent
                            width: root.px(30); height: root.px(30)
                            readonly property string iconName: button.modelData.icon ?? ""
                            source: !iconName ? "" : iconName.startsWith("/") || iconName.startsWith("file:")
                                ? FileUtils.fileUrl(iconName) : Quickshell.iconPath(iconName, true)
                            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                            mipmap: true
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                        }
                        ScalableSymbol {
                            anchors.centerIn: parent
                            visible: appIcon.status !== Image.Ready
                            iconSize: root.px(26)
                            color: root.colAccent
                            text: root.preview ? button.modelData.symbol : "apps"
                        }
                    }
                    ScalableText {
                        id: caption
                        anchors.top: tile.bottom
                        anchors.topMargin: root.px(root.illustrated ? 4 : 3)
                        width: parent.width
                        text: button.modelData.name
                        textFormat: Text.PlainText
                        font.pixelSize: root.px(root.illustrated ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small)
                        maximumLineCount: root.illustrated ? 2 : 1
                        wrapMode: root.illustrated ? Text.WordWrap : Text.NoWrap
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.weight: root.illustrated ? Font.DemiBold : Font.Normal
                        color: root.illustrated ? root.illustrationInk : root.colOnCard
                    }
                }
                StyledToolTip { visible: button.hovered && caption.truncated; text: button.modelData.name }
            }
            RippleButtonWithIcon {
                id: addFirst
                objectName: "chooseFirstFavorite"
                anchors.centerIn: parent
                visible: !grid.count && root.widgetActive && !root.preview
                materialIcon: "add"
                mainText: Translation.tr("Add an app")
                onClicked: picker.open()
            }
        }
    }
    Settings.FavoriteAppsPicker { id: picker }
}
