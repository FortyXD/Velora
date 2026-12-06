pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Dialogs
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import "."
import "FileLinks.js" as FileLinks

DesktopWidgetCard {
    id: root
    configEntryName: "fileShelf"
    readonly property var personal: preview ? ({}) : DesktopWidgets.personalFor(instanceUid)
    readonly property var links: personal.links ?? []
    readonly property var watchedUrls: updatesActive ? links.map(entry => entry.url) : []
    property int statusTicket: -1
    property string renameUrl: ""
    property bool fileDropHovered: false
    readonly property var samples: [{url: "", label: Translation.tr("Documents"), folder: true}, {url: "", label: Translation.tr("Plan.pdf")}]

    function pin(urls) {
        if (preview) return;
        const targets = Array.from(urls, url => String(url));
        DesktopWidgets.editLinks(instanceUid, "add", targets);
        const url = FileLinks.localUrl(targets[0]);
        const index = links.findIndex(entry => entry.url === url);
        if (index >= 0) entries.currentIndex = index;
    }
    function moveLink(url, delta) {
        const from = links.findIndex(entry => entry.url === url);
        const to = from + delta;
        if (from < 0 || to < 0 || to >= links.length) return;
        DesktopWidgets.editLinks(instanceUid, "move", [url], delta);
        entries.currentIndex = to;
    }
    function renameLink() {
        const title = renameField.text.trim();
        if (title && renameUrl)
            DesktopWidgets.editLinks(instanceUid, "rename", [renameUrl], title);
        renameUrl = "";
    }
    onWatchedUrlsChanged: if (statusTicket >= 0) ShelfStatus.subscribe(statusTicket, watchedUrls)
    Component.onCompleted: {
        if (!preview) {
            statusTicket = ++ShelfStatus.nextTicket;
            ShelfStatus.subscribe(statusTicket, watchedUrls);
        }
    }
    Component.onDestruction: if (statusTicket >= 0) ShelfStatus.subscribe(statusTicket, [])
    onWidgetActiveChanged: if (!widgetActive) { entries.releaseKeyboard(); renameUrl = ""; }
    function editLabel() {
        if (!renameUrl) return;
        renameField.forceActiveFocus();
        renameField.selectAll();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(5)
        RowLayout {
            Layout.fillWidth: true
            WidgetCardTitle { card: root; text: root.personal.title || Translation.tr("File shelf"); textFormat: Text.PlainText }
            WidgetCardAction {
                card: root; buttonIcon: "note_add"; label: Translation.tr("Pin files")
                enabled: !root.preview
                onClicked: files.open()
            }
            WidgetCardAction {
                card: root; buttonIcon: "create_new_folder"; label: Translation.tr("Pin a folder")
                enabled: !root.preview
                onClicked: folder.open()
            }
            WidgetCardAction {
                id: actions
                objectName: "shelfActions"
                card: root; buttonIcon: "more_vert"; label: Translation.tr("File actions")
                enabled: !root.preview
                onClicked: {
                    menu.targetUrl = entries.selectedUrl || (root.links.length === 1 ? root.links[0].url : "");
                    menu.popup(actions, Qt.point(0, actions.height));
                }
                FileEntryMenu {
                    id: menu
                    objectName: "shelfMenu"
                    view: entries
                    readonly property int index: root.links.findIndex(entry => entry.url === targetUrl)
                    available: index >= 0 && entries.statuses[targetUrl] !== "unavailable"
                    onClosed: if (root.renameUrl) Qt.callLater(root.editLabel)
                    QQC.MenuSeparator {}
                    QQC.MenuItem {
                        text: Translation.tr("Rename link")
                        enabled: menu.index >= 0
                        onTriggered: {
                            renameField.text = root.links[menu.index].label;
                            root.renameUrl = menu.targetUrl;
                            if (!menu.visible) Qt.callLater(root.editLabel);
                        }
                    }
                    QQC.MenuItem { text: Translation.tr("Move up"); enabled: menu.index > 0; onTriggered: root.moveLink(menu.targetUrl, -1) }
                    QQC.MenuItem { text: Translation.tr("Move down"); enabled: menu.index >= 0 && menu.index + 1 < root.links.length; onTriggered: root.moveLink(menu.targetUrl, 1) }
                    QQC.MenuItem {
                        text: Translation.tr("Unpin")
                        enabled: menu.index >= 0
                        onTriggered: DesktopWidgets.editLinks(root.instanceUid, "remove", [menu.targetUrl])
                    }
                    QQC.MenuSeparator {}
                    QQC.MenuItem { text: Translation.tr("Pin files"); onTriggered: files.open() }
                    QQC.MenuItem { text: Translation.tr("Pin a folder"); onTriggered: folder.open() }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: !!root.renameUrl
            ToolbarTextField {
                id: renameField
                renderType: TextInput.CurveRendering
                objectName: "shelfLabel"
                Layout.fillWidth: true
                Layout.fillHeight: false
                placeholderText: Translation.tr("Link name")
                onAccepted: root.renameLink()
                Keys.onEscapePressed: root.renameUrl = ""
            }
            WidgetCardAction { card: root; buttonIcon: "check"; label: Translation.tr("Save"); onClicked: root.renameLink() }
            WidgetCardAction { card: root; buttonIcon: "close"; label: Translation.tr("Cancel"); onClicked: root.renameUrl = "" }
        }
        FileWidgetView {
            id: entries
            objectName: "shelfFiles"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            card: root
            pinned: true
            keyboardMenu: actions.hovered || menu.visible || !!root.renameUrl
            onContextRequested: (url, point) => menu.openFor(url, point)
            model: root.preview ? root.samples : root.links
            statuses: root.preview ? ({}) : ShelfStatus.status
            grid: root.configEntry?.view === "grid"
            emptyText: Translation.tr("Drop files or folders here to pin them")
            emptyAction: Translation.tr("Pin a folder")
            onEmptyActionRequested: folder.open()
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: root.fileDropHovered
        radius: root.illustrated ? root.illustrationRadius : Appearance.rounding.large
        color: root.illustrated ? root.illustrationPaper : root.colLayer
        border.color: root.colAccent
        border.width: root.px(2)
        ScalableText { anchors.centerIn: parent; text: Translation.tr("Pin here"); font.pixelSize: root.px(Appearance.font.pixelSize.small); color: root.colOnCard }
    }
    FileDialog {
        id: files
        title: Translation.tr("Pin files")
        acceptLabel: title
        fileMode: FileDialog.OpenFiles
        onAccepted: root.pin(selectedFiles)
    }
    FolderDialog {
        id: folder
        objectName: "shelfFolderPicker"
        title: Translation.tr("Pin a folder")
        acceptLabel: title
        onAccepted: root.pin([selectedFolder])
    }
}
