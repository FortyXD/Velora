pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import qs.services
import qs.modules.common
import qs.modules.ii.background.widgets
import "."
import "FileLinks.js" as FileLinks

DesktopWidgetCard {
    id: root
    configEntryName: "folder"
    readonly property var personal: preview ? ({}) : DesktopWidgets.personalFor(instanceUid)
    readonly property string directory: FileLinks.localUrl(personal.folder || "")
    readonly property var samples: [{url: "", label: Translation.tr("Documents"), folder: true},
        {url: "", label: Translation.tr("Downloads"), folder: true}, {url: "", label: Translation.tr("Report.pdf")}]
    onWidgetActiveChanged: if (!widgetActive) entries.releaseKeyboard()
    function chooseFolder() {
        if (directory) picker.currentFolder = directory;
        picker.open();
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(5)
        RowLayout {
            Layout.fillWidth: true
            WidgetCardTitle {
                card: root
                text: root.personal.title || (root.directory ? FileLinks.label(root.directory) : Translation.tr("Folder"))
                textFormat: Text.PlainText
            }
            WidgetCardAction {
                card: root; buttonIcon: "folder_open"; label: Translation.tr("Open folder")
                enabled: !!root.directory && !root.preview
                onClicked: Qt.openUrlExternally(root.directory)
            }
            WidgetCardAction {
                card: root; buttonIcon: "drive_file_move"; label: Translation.tr("Choose folder")
                enabled: !root.preview
                onClicked: root.chooseFolder()
            }
        }
        FileWidgetView {
            id: entries
            objectName: "folderFiles"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            card: root
            grid: root.configEntry?.view === "grid"
            folderModel: !root.preview
            model: root.preview ? root.samples : listing.item
            keyboardMenu: menu.visible
            onContextRequested: (url, point) => menu.openFor(url, point)
            emptyText: root.directory ? Translation.tr("No files to show") : Translation.tr("Choose a folder to show its files")
            emptyAction: root.directory ? "" : Translation.tr("Choose folder")
            onEmptyActionRequested: root.chooseFolder()
        }
    }
    FileEntryMenu {
        id: menu
        objectName: "folderEntryMenu"
        view: entries
        available: !!targetUrl && listing.item?.count > 0 && listing.item.indexOf(targetUrl) >= 0
    }
    Loader {
        id: listing
        active: !root.preview && root.widgetActive && !!root.directory
        sourceComponent: FolderListModel {
            folder: root.directory
            showDotAndDotDot: false
            showHidden: false
            showDirsFirst: true
        }
    }
    FolderDialog {
        id: picker
        title: Translation.tr("Choose folder")
        acceptLabel: title
        onAccepted: {
            const directory = FileLinks.localUrl(selectedFolder);
            if (directory) DesktopWidgets.setPersonal(root.instanceUid, {folder: directory});
        }
    }
}
