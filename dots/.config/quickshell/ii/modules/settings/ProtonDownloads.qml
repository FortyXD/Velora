pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import qs.modules.common.widgets
import qs.services

ContentSection {
    id: root
    required property string helper
    required property bool opened
    required property var builds
    readonly property var installedTags: builds.map(path => path.split("/").pop().replace(/-x86_64$/, ""))
    signal installed()
    title: Translation.tr("Available Proton versions")

    Process {
        id: download
        property string source: ""
        property string tag: ""
        property string progress: ""
        property string errorMessage: ""
        function start(source, tag) {
            if (running) return;
            this.source = source;
            this.tag = tag;
            progress = "";
            errorMessage = "";
            command = [root.helper, "windows-apps", "download", source, tag];
            running = true;
        }
        stderr: SplitParser {
            onRead: line => { if (line.trim()) download.progress = Translation.tr(line.trim().replace(/^Velora: /, "")); }
        }
        onExited: (code, status) => {
            if (code || status) download.errorMessage = progress || Translation.tr("The operation failed. Try again.");
            else root.installed();
        }
    }

    Repeater {
        model: ["umu", "ge"]
        delegate: ColumnLayout {
            id: list
            required property string modelData
            property var versions: []
            property int nextPage: 0
            property int visibleCount: 5
            property bool loaded: false
            property string errorMessage: ""
            Layout.fillWidth: true
            spacing: 0

            function fetch(page) {
                if (!root.opened || lookup.running) return;
                errorMessage = "";
                lookup.page = page;
                lookup.command = [root.helper, "windows-apps", "releases", modelData, String(page)];
                lookup.running = true;
            }
            function loadIfNeeded() {
                if (!loaded) fetch(1);
            }
            Component.onCompleted: Qt.callLater(loadIfNeeded)
            Connections {
                target: root
                function onOpenedChanged() { if (root.opened) Qt.callLater(list.loadIfNeeded); }
            }
            Process {
                id: lookup
                property int page: 1
                stdout: StdioCollector { id: reply }
                stderr: StdioCollector { id: errors }
                onExited: (code, status) => {
                    if (code || status) {
                        list.errorMessage = errors.text.trim().replace(/^Velora: /, "") || Translation.tr("The operation failed. Try again.");
                        return;
                    }
                    try {
                        const batch = JSON.parse(reply.text);
                        const previous = page === 1 ? [] : list.versions;
                        list.versions = previous.concat(batch.versions.filter(item => !previous.some(old => old.tag === item.tag)));
                        list.visibleCount = page === 1 ? 5 : previous.length + 5;
                        list.nextPage = batch.nextPage ?? 0;
                        list.loaded = true;
                    } catch (error) {
                        list.errorMessage = String(error);
                    }
                }
            }
            ConfigNavRow {
                objectName: "windowsReleases-" + list.modelData
                title: list.modelData === "umu" ? "UMU-Proton" : "GE-Proton"
                buttonIcon: "cloud_download"
                trailingIcon: "refresh"
                valueText: lookup.running ? Translation.tr("Checking…") : Translation.tr("Refresh")
                description: list.errorMessage || (list.loaded && !list.versions.length ? Translation.tr("No compatible releases found.") : "")
                enabled: !lookup.running
                onClicked: list.fetch(1)
            }
            Repeater {
                model: list.versions.slice(0, list.visibleCount)
                delegate: ConfigNavRow {
                    required property var modelData
                    objectName: "windowsRelease-" + modelData.tag
                    readonly property bool installed: root.builds.includes(modelData.path) || root.installedTags.includes(modelData.tag)
                    readonly property bool selected: download.source === list.modelData && download.tag === modelData.tag
                    title: modelData.tag
                    description: selected && download.errorMessage ? download.errorMessage : Math.ceil(modelData.bytes / 1048576) + " MiB"
                    valueText: installed ? Translation.tr("Installed") : selected && download.running
                        ? (download.progress || Translation.tr("Working…")) : Translation.tr("Download")
                    buttonIcon: "layers"
                    trailingIcon: installed ? "check" : "download"
                    enabled: !installed && !download.running
                    onClicked: download.start(list.modelData, modelData.tag)
                }
            }
            ConfigNavRow {
                objectName: "windowsOlder-" + list.modelData
                visible: list.visibleCount < list.versions.length || list.nextPage > 0
                enabled: !lookup.running
                title: Translation.tr("Show older releases")
                buttonIcon: "expand_more"
                onClicked: {
                    if (list.visibleCount < list.versions.length) list.visibleCount += 5;
                    else list.fetch(list.nextPage);
                }
            }
        }
    }
}
