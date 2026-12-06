pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../ii/background/widgets/files/FileLinks.js" as FileLinks

ContentSection {
    id: root
    required property string uid
    required property string widgetType
    readonly property var personal: DesktopWidgets.personalFor(uid) ?? ({})
    readonly property var links: personal.links ?? []
    readonly property bool shelf: widgetType === "fileShelf"
    title: root.shelf ? Translation.tr("Pinned files") : Translation.tr("Folder")
    icon: root.shelf ? "bookmarks" : "folder"

    ConfigComboRow {
        icon: "view_list"
        text: Translation.tr("View")
        readonly property var record: DesktopWidgets.allItems.find(item => item.uid === root.uid)
        currentValue: DesktopWidgets.optionsFor(record)?.view ?? "list"
        options: [{value: "list", displayName: Translation.tr("List"), icon: "view_list"},
            {value: "grid", displayName: Translation.tr("Grid"), icon: "grid_view"}]
        onSelected: value => DesktopWidgets.setOption(root.uid, "view", value)
    }

    function addLinks(urls) {
        DesktopWidgets.editLinks(root.uid, "add", Array.from(urls, url => String(url)));
    }
    function chooseFolder() {
        if (!shelf && personal.folder) folderPicker.currentFolder = personal.folder;
        folderPicker.open();
    }
    WidgetTextOption {
        visible: root.shelf
        label: Translation.tr("Title")
        icon: "title"
        savedValue: root.personal.title ?? ""
        placeholderText: Translation.tr("Pinned files")
        onCommitted: newValue => DesktopWidgets.setPersonal(root.uid, {title: newValue})
    }
    ConfigNavRow {
        title: root.shelf ? Translation.tr("Add files") : Translation.tr("Choose folder")
        buttonIcon: root.shelf ? "note_add" : "folder_open"
        description: root.shelf ? Translation.tr("You can also drop files or folders here.") : FileUtils.localPath(root.personal.folder ?? "")
        onClicked: if (root.shelf) filePicker.open(); else root.chooseFolder()
        DropArea {
            anchors.fill: parent
            enabled: root.shelf
            onEntered: drag => FileLinks.acceptDrop(drag)
            onPositionChanged: drag => FileLinks.acceptDrop(drag)
            onDropped: drop => {
                const links = FileLinks.add([], drop.urls);
                if (!links.length) { drop.accepted = false; return; }
                if (FileLinks.acceptDrop(drop)) root.addLinks(links.map(entry => entry.url));
            }
        }
    }
    ConfigNavRow {
        visible: root.shelf
        title: Translation.tr("Pin a folder")
        buttonIcon: "create_new_folder"
        onClicked: root.chooseFolder()
    }
    Repeater {
        model: root.shelf ? root.links : []
        delegate: RowLayout {
            id: row
            required property var modelData
            Layout.fillWidth: true
            Layout.margins: 8
            ConfigIconTile { icon: "link" }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.label || FileUtils.fileNameForUrl(row.modelData.url)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    text: FileUtils.localPath(row.modelData.url)
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    color: Appearance.colors.colSubtext
                    font.pixelSize: Appearance.font.pixelSize.smaller
                }
            }
            RippleButtonWithIcon {
                materialIcon: "link_off"
                mainText: Translation.tr("Unpin")
                Accessible.name: Translation.tr("Unpin %1").arg(row.modelData.label)
                onClicked: DesktopWidgets.editLinks(root.uid, "remove", [row.modelData.url])
            }
        }
    }
    FileDialog {
        id: filePicker
        title: Translation.tr("Add files")
        acceptLabel: title
        fileMode: FileDialog.OpenFiles
        onAccepted: root.addLinks(selectedFiles)
    }
    FolderDialog {
        id: folderPicker
        title: root.shelf ? Translation.tr("Pin a folder") : Translation.tr("Choose folder")
        acceptLabel: title
        onAccepted: {
            if (root.shelf) root.addLinks([selectedFolder]);
            else {
                const url = FileLinks.localUrl(selectedFolder);
                if (url) DesktopWidgets.setPersonal(root.uid, {folder: url});
            }
        }
    }
}
