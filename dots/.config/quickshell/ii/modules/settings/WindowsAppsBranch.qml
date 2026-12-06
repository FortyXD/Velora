pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services

SettingsBranch {
    id: root
    key: "windows-apps"
    objectName: "windowsAppsBranch"
    readonly property bool opened: page.pageShown && shown
    readonly property string helper: Quickshell.shellPath("scripts/helper")
    property var library: ({enabled: false, apps: [], builds: []})
    property bool loaded: false
    property string action: ""
    property string progress: ""
    property string errorMessage: ""
    readonly property string enableAction: {
        if (library.systemSetup) return "setup-system";
        if (library.problem) return "";
        return "enable";
    }
    property string appId: ""
    readonly property var app: library.apps.find(item => item.id === appId) ?? null
    readonly property bool canManage: !!app?.group && !app.deleting
    property var candidates: null
    property string wineFolder: ""
    property bool confirmPurge: false
    property bool pendingRefresh: false
    readonly property string defaultRunnerName: library.runner && library.runner !== "auto"
        ? library.runner.split("/").pop() : Translation.tr("Automatic (UMU-Proton)")
    property var pendingFiles: {
        try { return JSON.parse(Quickshell.env("QS_WINDOWS_FILES") || "[]"); } catch (_) { return []; }
    }

    function run(action, ...args) {
        if (worker.running || root.action) {
            if (action === "status") root.pendingRefresh = true;
            return;
        }
        if (action !== "status") root.errorMessage = "";
        root.progress = "";
        root.action = action;
        worker.command = [helper, "windows-apps", action, ...args];
        worker.running = true;
    }
    function browseImports(folder) {
        wineFolder = folder;
        run("discover", ...(folder ? [folder] : []));
    }
    function chooseFolder(action) {
        folderDialog.purpose = action;
        folderDialog.open();
    }
    function pickFile(action) {
        fileDialog.purpose = action;
        fileDialog.open();
    }
    function refresh(clearError = false) {
        if (!opened) return;
        if (clearError) errorMessage = "";
        run("status");
    }
    onOpenedChanged: if (opened) Qt.callLater(refresh, true)
    Component.onCompleted: if (opened) Qt.callLater(refresh)
    onAppIdChanged: confirmPurge = false

    FileView {
        path: root.opened && root.loaded && root.library.enabled ? FileUtils.trimFileProtocol(Directories.state) + "/velora/windows-apps/library.json" : ""
        watchChanges: true
        onFileChanged: root.refresh()
    }
    Process {
        id: worker
        stdout: StdioCollector { id: reply }
        stderr: SplitParser {
            onRead: line => { if (line.trim()) root.progress = Translation.tr(line.trim().replace(/^Velora: /, "")); }
        }
        onExited: (code, status) => {
            const finished = root.action;
            root.action = "";
            if (code !== 0 || status !== 0) {
                root.errorMessage = root.progress || Translation.tr("The operation failed. Try again.");
            } else {
                try {
                    if (finished === "status") {
                        root.library = JSON.parse(reply.text);
                        root.loaded = true;
                        if (!root.library.enabled) root.candidates = null;
                        if (root.library.enabled && root.pendingFiles.length) {
                            const files = root.pendingFiles;
                            root.pendingFiles = [];
                            for (const path of files) Quickshell.execDetached([root.helper, "windows-apps", "open", path]);
                        }
                    } else if (finished === "discover") {
                        root.candidates = JSON.parse(reply.text);
                    }
                } catch (error) {
                    root.errorMessage = String(error);
                }
            }
            if (root.pendingRefresh || (finished !== "status" && finished !== "discover")) {
                root.pendingRefresh = false;
                Qt.callLater(root.refresh);
            }
        }
    }
    FileDialog {
        id: fileDialog
        property string purpose
        nameFilters: purpose === "open" ? ["Windows (*.exe *.EXE *.msi *.MSI)"] : ["Windows (*.exe *.EXE)"]
        onAccepted: {
            const path = FileUtils.localPath(selectedFile.toString());
            if (purpose === "relocate") root.run("relocate", root.appId, path);
            else if (purpose === "add") root.run("add", path);
            else Quickshell.execDetached([root.helper, "windows-apps", "open", path]);
        }
    }
    FolderDialog {
        id: folderDialog
        property string purpose
        onAccepted: {
            const path = FileUtils.localPath(selectedFolder.toString());
            if (purpose === "discover") root.browseImports(path);
            else root.run("configure", purpose, "runner", path);
        }
    }

    component Runner: ConfigComboRow {
        required property var entry
        readonly property string selectedPath: entry.runner || ""
        objectName: "windowsRunner-" + entry.id
        text: entry.name
        description: entry.kind === "wine" ? Translation.tr("Runs in the existing Wine prefix.") : Translation.tr("Proton version")
        icon: "apps"
        enabled: !entry.deleting
        options: [{value: "", displayName: entry.kind === "wine" ? Translation.tr("Use Wine") : Translation.tr("Default · %1").arg(root.defaultRunnerName)},
                  {value: "auto", displayName: Translation.tr("Automatic (UMU-Proton)")},
                  ...[...new Set([...root.library.builds, ...(selectedPath && selectedPath !== "auto" ? [selectedPath] : [])])].map(path => ({
                      value: path, displayName: path.split("/").pop(), description: path
                  })), {value: "browse", displayName: Translation.tr("Choose Proton folder…")}]
        currentValue: selectedPath
        onSelected: value => {
            if (value === "browse") root.chooseFolder(entry.id);
            else root.run("configure", entry.id, "runner", value);
        }
    }
    ContentSection {
        title: Translation.tr("Windows applications")
        ConfigSwitch {
            objectName: "windowsAppsToggle"
            text: Translation.tr("Run Windows applications")
            buttonIcon: "apps"
            checked: !!root.library.enabled
            autoToggle: false
            enabled: root.loaded && !root.action && (checked || root.enableAction.length > 0)
            description: {
                if (root.library.systemSetup)
                    return Translation.tr("Authorize the system update to set up multilib and install the required packages.");
                if (root.library.problem)
                    return Translation.tr(root.library.problem);
                return Translation.tr("Open EXE and MSI files in Dolphin and add programs to the application menu.");
            }
            onClicked: root.run(checked ? "disable" : root.enableAction)
        }
        DialogButton {
            visible: !!root.library.problem || !!root.errorMessage
            enabled: !root.action
            buttonText: Translation.tr("Check again")
            onClicked: root.refresh(true)
        }
        StyledText {
            Layout.fillWidth: true
            Layout.margins: 10
            visible: text.length > 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.errorMessage || (root.action && root.action !== "status" ? (root.progress || Translation.tr("Working…")) : "")
        }
        ConfigNavRow {
            visible: !!root.library.setupLog
            title: Translation.tr("Proton setup log")
            buttonIcon: "description"
            onClicked: Qt.openUrlExternally(FileUtils.fileUrl(root.library.setupLog))
        }
        ConfigNavRow {
            visible: root.library.enabled && !root.library.prepared
            enabled: !root.action && root.enableAction.length > 0
            title: Translation.tr("Prepare Proton")
            buttonIcon: "download"
            onClicked: root.run(root.enableAction)
        }
    }
    ContentSection {
        title: Translation.tr("Installed Proton versions")
        description: Translation.tr("Choose the default Proton version for Windows applications.")
        enabled: root.loaded && !root.action
        ConfigNavRow {
            title: Translation.tr("Automatic (UMU-Proton)")
            buttonIcon: "auto_awesome"
            trailingIcon: !root.library.runner || root.library.runner === "auto" ? "radio_button_checked" : "radio_button_unchecked"
            onClicked: root.run("configure", "default", "runner", "")
        }
        Repeater {
            model: root.library.builds
            delegate: ConfigNavRow {
                required property string modelData
                objectName: "windowsBuild-" + modelData
                title: modelData.split("/").pop()
                description: modelData
                buttonIcon: "layers"
                trailingIcon: root.library.runner === modelData ? "radio_button_checked" : "radio_button_unchecked"
                onClicked: root.run("configure", "default", "runner", modelData)
            }
        }
        StyledText {
            Layout.margins: 10
            visible: root.loaded && !root.library.builds.length
            text: Translation.tr("No installed Proton versions.")
        }
        ConfigNavRow {
            title: Translation.tr("Choose Proton folder…")
            buttonIcon: "folder_open"
            onClicked: root.chooseFolder("default")
        }
    }
    ProtonDownloads {
        helper: root.helper
        opened: root.opened
        builds: root.library.builds
        onInstalled: root.refresh()
    }
    ContentSection {
        visible: root.library.enabled
        enabled: !root.action
        title: Translation.tr("Applications")
        ConfigNavRow {
            title: Translation.tr("Open a Windows file…")
            buttonIcon: "file_open"
            onClicked: root.pickFile("open")
        }
        ConfigNavRow {
            title: Translation.tr("Add a portable EXE…")
            buttonIcon: "add"
            onClicked: root.pickFile("add")
        }
        ConfigNavRow {
            title: Translation.tr("Import from Wine or Steam")
            buttonIcon: "download"
            onClicked: root.browseImports("")
        }
        ConfigNavRow {
            visible: root.candidates !== null
            title: Translation.tr("Choose another Wine prefix…")
            buttonIcon: "folder_open"
            onClicked: root.chooseFolder("discover")
        }
        StyledText {
            Layout.margins: 10
            visible: root.candidates !== null && root.candidates.length === 0
            text: Translation.tr("No Windows applications found.")
        }
        Repeater {
            model: root.candidates ?? []
            delegate: ConfigNavRow {
                required property var modelData
                readonly property bool imported: root.library.apps.some(item => item.id === modelData.id)
                title: modelData.name
                description: modelData.kind === "steam" ? "Steam" : modelData.prefix
                buttonIcon: imported ? "check" : "add"
                enabled: !imported
                onClicked: root.run("import", modelData.id, ...(root.wineFolder ? [root.wineFolder] : []))
            }
        }
        StyledText {
            Layout.margins: 10
            Layout.fillWidth: true
            visible: !root.library.apps.length
            wrapMode: Text.Wrap
            text: Translation.tr("Install a Windows application or add a portable EXE to choose its Proton version here.")
        }
        Repeater {
            model: root.library.apps
            delegate: RowLayout {
                id: appRow
                required property var modelData
                Layout.fillWidth: true
                spacing: 2
                Runner {
                    visible: appRow.modelData.kind !== "steam"
                    entry: appRow.modelData
                }
                ConfigNavRow {
                    visible: appRow.modelData.kind === "steam"
                    title: appRow.modelData.name
                    description: Translation.tr("Choose the Proton version in Steam compatibility settings.")
                    buttonIcon: "sports_esports"
                    trailingIcon: "open_in_new"
                    onClicked: {
                        const client = appRow.modelData.client === "flatpak" ? ["flatpak", "run", "com.valvesoftware.Steam"] : ["steam"];
                        Quickshell.execDetached([...client, "steam://gameproperties/" + appRow.modelData.appid + "/compatibility"]);
                    }
                }
                IconToolbarButton {
                    Layout.fillHeight: false
                    Layout.rightMargin: 8
                    implicitHeight: 36
                    text: "settings"
                    toggled: root.appId === appRow.modelData.id
                    Accessible.name: Translation.tr("Application settings") + " · " + appRow.modelData.name
                    StyledToolTip { text: Translation.tr("Application settings") }
                    onClicked: root.appId = root.appId === appRow.modelData.id ? "" : appRow.modelData.id
                }
            }
        }
    }
    ContentSection {
        visible: !!root.app && root.library.enabled
        enabled: !root.action
        title: root.app?.name ?? ""
        description: root.app?.group ? (root.app.siblings.length > 1 ? Translation.tr("Shared environment: %1").arg(root.app.siblings.join(", ")) : "")
            : (root.app?.kind === "steam" ? Translation.tr("Managed by Steam") : Translation.tr("Managed by Wine"))
        ConfigNavRow {
            visible: !root.app?.deleting
            title: Translation.tr("Launch")
            buttonIcon: "play_arrow"
            onClicked: Quickshell.execDetached([root.helper, "windows-apps", "launch", root.appId])
        }
        ConfigTextRow {
            visible: root.canManage
            label: Translation.tr("Launch arguments")
            wrapMode: TextEdit.NoWrap
            value: root.app?.arguments ?? ""
            onEditingFinished: if (root.app && value !== root.app.arguments) root.run("configure", root.appId, "arguments", value)
        }
        ConfigTextRow {
            id: verbs
            visible: root.canManage
            label: Translation.tr("Winetricks components")
            placeholderText: "vcrun2022 corefonts"
            wrapMode: TextEdit.NoWrap
        }
        DialogButton {
            visible: root.canManage
            enabled: !!verbs.value.trim()
            buttonText: Translation.tr("Install components")
            onClicked: root.run("winetricks", root.appId, verbs.value)
        }
        ConfigNavRow {
            visible: root.app?.kind === "portable" && !root.app.deleting
            title: Translation.tr("Locate the moved executable")
            buttonIcon: "file_open"
            onClicked: root.pickFile("relocate")
        }
        ConfigNavRow {
            visible: !!root.app?.log
            title: Translation.tr("Last launch log")
            buttonIcon: "description"
            onClicked: Qt.openUrlExternally(FileUtils.fileUrl(root.app.log))
        }
        ConfigNavRow {
            visible: !root.app?.deleting
            title: Translation.tr("Remove from Velora")
            buttonIcon: "remove_circle"
            onClicked: root.run("remove", root.appId)
        }
        ConfigNavRow {
            visible: !!root.app?.group
            title: root.app?.deleting ? Translation.tr("Finish deleting environment") : root.confirmPurge ? Translation.tr("Confirm deletion of this environment") : Translation.tr("Delete environment and its data…")
            description: root.confirmPurge ? (root.app?.siblings ?? []).join(", ") : ""
            buttonIcon: "delete"
            onClicked: {
                if (root.confirmPurge || root.app?.deleting) root.run("purge", root.appId);
                root.confirmPurge = !root.confirmPurge;
            }
        }
    }
}
