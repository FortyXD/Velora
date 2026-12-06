pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import "FileLinks.js" as FileLinks

GridView {
    id: view
    required property var card
    required property string emptyText
    property string emptyAction: ""
    signal emptyActionRequested()
    signal contextRequested(string url, point position)
    property bool grid: false
    property bool pinned: false
    property bool folderModel: false
    property var statuses: ({})
    readonly property string selectedUrl: currentItem?.entryUrl ?? ""
    readonly property bool available: !!selectedUrl && currentItem?.available === true
    property bool requestingFocus: false
    property bool keyboardMenu: false
    readonly property bool wantsKeyboard: !card.preview && card.widgetActive && (requestingFocus || keyboardMenu || pointer.hovered)

    implicitWidth: view.card.px(262)
    implicitHeight: view.card.px(144)
    clip: true
    currentIndex: -1
    cellWidth: grid ? width / Math.max(1, Math.floor(width / card.px(card.illustrated && pinned ? 106 : 85))) : width
    cellHeight: card.px(grid ? (card.illustrated && pinned ? 69 : 65) : (card.illustrated && pinned ? 40 : 35))
    boundsBehavior: Flickable.StopAtBounds
    keyNavigationEnabled: true
    QQC.ScrollBar.vertical: QQC.ScrollBar {}

    function select(index) {
        if (card.preview) return;
        currentIndex = index;
        requestingFocus = true;
        forceActiveFocus();
    }
    function releaseKeyboard() {
        requestingFocus = false;
    }
    function showContext(cell, x, y) {
        if (card.preview || !card.widgetActive || !cell?.entryUrl) return;
        select(cell.index);
        contextRequested(cell.entryUrl, cell.mapToItem(view, x, y));
    }
    function openSelection(target = selectedUrl) {
        const url = FileLinks.localUrl(target);
        if (!card.preview && url && statuses[url] !== "unavailable") Qt.openUrlExternally(url);
    }
    function previewSelection(target = selectedUrl) {
        const url = FileLinks.localUrl(target);
        if (!card.preview && url && statuses[url] !== "unavailable")
            Quickshell.execDetached([Quickshell.shellPath("scripts/maintenance/velora.sh"), "preview", "--", FileUtils.localPath(url)]);
    }
    // On-demand layer keyboard focus is acquired on pointer press. Register interest before that press.
    HoverHandler { id: pointer; enabled: !view.card.preview && view.card.widgetActive }
    onWantsKeyboardChanged: GlobalStates.desktopWidgetEditing = wantsKeyboard
    onActiveFocusChanged: if (!activeFocus) releaseKeyboard()
    onVisibleChanged: if (!visible) releaseKeyboard()
    Component.onDestruction: if (wantsKeyboard) GlobalStates.desktopWidgetEditing = false
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
            if (!currentItem) return;
            showContext(currentItem, currentItem.width / 2, currentItem.height / 2);
        } else if (event.key === Qt.Key_Space) previewSelection();
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) openSelection();
        else if (event.key === Qt.Key_Escape) { currentIndex = -1; releaseKeyboard(); }
        else return;
        event.accepted = true;
    }
    Column {
        anchors.centerIn: parent
        width: parent.width - view.card.px(16)
        spacing: view.card.px(6)
        visible: view.count === 0
        WidgetCardPlaceholder {
            anchors.centerIn: undefined
            width: parent.width
            card: view.card
            symbol: view.pinned ? "add_link" : "folder_open"
            text: view.emptyText
        }
        RippleButtonWithIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !view.card.preview && !!view.emptyAction
            materialIcon: "folder_open"
            mainText: view.emptyAction
            onClicked: view.emptyActionRequested()
        }
    }
    delegate: Item {
        id: cell
        required property int index
        required property var model
        readonly property var entry: view.folderModel ? model : model.modelData
        readonly property string entryUrl: view.folderModel ? FileUtils.fileUrl(String(entry?.filePath ?? ""))
            : String(entry?.url ?? "")
        readonly property bool available: view.statuses[entryUrl] !== "unavailable"
        readonly property string label: view.folderModel ? String(entry?.fileName ?? "") : String(entry?.label || (entryUrl ? FileLinks.label(entryUrl) : ""))
        readonly property bool directory: view.folderModel ? entry?.fileIsDir === true : view.statuses[entryUrl] === "folder" || entry?.folder === true
        readonly property bool shelfTile: view.card.illustrated && view.pinned
        readonly property bool highlighted: GridView.isCurrentItem || hover.hovered
        width: view.cellWidth
        height: view.cellHeight
        Accessible.role: Accessible.ListItem
        Accessible.name: label
        Accessible.onPressAction: view.select(index)
        Rectangle {
            anchors.fill: parent
            anchors.margins: view.card.px(cell.shelfTile ? 3 : 1)
            radius: cell.shelfTile ? Math.min(view.card.illustrationRadius * 0.6, height / 2) : view.card.px(Appearance.rounding.small)
            color: cell.shelfTile ? view.card.illustrationPaper : cell.highlighted ? view.card.colLayer : "transparent"
            border.width: view.card.illustrated && cell.highlighted ? 2 : 0
            border.color: view.card.illustrationAccent
        }
        ScalableSymbol {
            id: fileIcon
            x: cell.shelfTile ? view.card.px(11) : view.grid ? (cell.width - width) / 2 : view.card.px(7)
            y: view.grid ? view.card.px(cell.shelfTile ? 7 : 3) : (cell.height - height) / 2
            text: !cell.available ? "link_off" : cell.directory ? "folder" : view.card.illustrated ? "description" : "draft"
            color: view.card.illustrated ? view.card.illustrationInk : view.card.colAccent
            fill: view.card.illustrated && cell.available ? 1 : 0
            iconSize: view.card.px(view.grid ? (cell.shelfTile ? 28 : view.card.illustrated ? 33 : 26) : 20)
        }
        ScalableSymbol {
            id: linkMark
            anchors.right: parent.right
            anchors.rightMargin: view.card.px(9)
            y: view.grid ? view.card.px(8) : (cell.height - height) / 2
            visible: cell.shelfTile && cell.available
            text: "link"
            iconSize: view.card.px(15)
            color: ColorUtils.mix(view.card.illustrationInk, view.card.illustrationPaper, 0.64)
        }
        ScalableText {
            x: view.grid ? view.card.px(cell.shelfTile ? 11 : 2) : fileIcon.x + fileIcon.width + view.card.px(8)
            y: !view.grid ? (cell.height - height) / 2 : cell.shelfTile ? cell.height - height - view.card.px(7) : fileIcon.y + fileIcon.height + view.card.px(2)
            width: cell.width - x - (cell.shelfTile && !view.grid ? linkMark.width + view.card.px(13) : view.card.px(cell.shelfTile ? 10 : 5))
            horizontalAlignment: view.grid && !cell.shelfTile ? Text.AlignHCenter : Text.AlignLeft
            elide: Text.ElideRight
            text: cell.available ? cell.label : cell.label + " · " + Translation.tr("Unavailable")
            color: !cell.available ? view.card.colOnCardVariant : view.card.illustrated ? view.card.illustrationInk : view.card.colOnCard
            font.pixelSize: view.card.px(view.card.illustrated && view.grid && !view.pinned ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small)
            font.weight: view.card.illustrated ? Font.DemiBold : Font.Normal
            textFormat: Text.PlainText
        }
        HoverHandler { id: hover }
        TapHandler {
            enabled: !view.card.preview
            onTapped: view.select(cell.index)
            onDoubleTapped: { view.select(cell.index); view.openSelection(); }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !view.card.preview && view.card.widgetActive
            acceptedButtons: Qt.RightButton
            onClicked: mouse => view.showContext(cell, mouse.x, mouse.y)
        }
        StyledToolTip {
            visible: hover.hovered && cell.entryUrl.length > 0
            text: FileUtils.localPath(cell.entryUrl)
        }
    }
}
