import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions

/**
 * Software Update, opened from General: where Velora stands against GitHub, and how it checks.
 */
ContentPage {
    id: root

    property var updateStatus: ({})
    property var updateSettings: ({ channel: "branch", automatic_checks: true })
    property string updateError: ""
    property var installation: ({})
    property bool showUpdateDetails: false
    readonly property bool installing: installation.status === "starting" || installation.status === "running"
    readonly property bool needsFinish: updateStatus.installation_pending === true && updateStatus.behind === 0
    readonly property bool localChangesBlockUpdate: updateStatus.local_changes_block_update
        ?? (updateStatus.dirty === true && !(needsFinish && updateStatus.current && updateStatus.current === updateStatus.target))
    readonly property string veloraCommand: Quickshell.shellPath("scripts/maintenance/velora.sh")
    readonly property bool busy: installing || startInstallation.running || checkVeloraUpdates.running || saveUpdateSettings.running || loadUpdateSettings.running

    function installUpdate() {
        root.updateError = "";
        root.installation = ({ status: "starting", phase: "checking" });
        startInstallation.running = true;
    }

    function installMessage() {
        switch (installation.phase) {
        case "checking": return Translation.tr("Checking for updates…");
        case "fetching": return Translation.tr("Downloading Velora…");
        case "authorizing": return Translation.tr("Waiting for administrator authorization…");
        case "dependencies": return Translation.tr("Checking package dependencies…");
        case "syncing": return Translation.tr("Synchronizing package databases…");
        case "downloading": return Translation.tr("Downloading system packages…");
        case "verifying": return Translation.tr("Verifying packages…");
        case "packages": return Translation.tr("Installing system packages…");
        case "hooks": return Translation.tr("Finishing the package transaction…");
        case "services": return Translation.tr("Configuring system services…");
        case "building": return Translation.tr("Preparing desktop tools…");
        case "translator": return Translation.tr("Preparing the offline translator…");
        case "configuring": return Translation.tr("Applying desktop settings…");
        case "installing": return Translation.tr("Installing the update and its dependencies…");
        default: return Translation.tr("Preparing the update…");
        }
    }

    function installActivity() {
        const lines = installation.tail ?? [];
        const last = (lines[lines.length - 1] ?? "").trim();
        if (installation.phase === "downloading") {
            const file = /^(\S+) downloading\.\.\.$/.exec(last);
            if (file) return Translation.tr("Package download log · %1").arg(file[1]);
        } else if (installation.phase === "building" || installation.phase === "translator") {
            const crate = /^Compiling (\S+) (v\S+)/.exec(last);
            if (crate) return Translation.tr("Build log · %1").arg(crate[1] + " " + crate[2]);
        }
        return Translation.tr("You can close Settings. The update will continue in the background.");
    }

    function applyInstallation(state) {
        if ((state.updated_at ?? 0) < (installation.updated_at ?? 0)) return;
        root.installation = state;
        if (state.status === "succeeded") updateStateFile.reload();
    }

    function configureUpdates(options) {
        root.updateError = "";
        saveUpdateSettings.command = [root.veloraCommand, "update-settings", ...options];
        saveUpdateSettings.running = true;
    }

    function loadSettingsIfShown() {
        if (pageShown && !loadUpdateSettings.running)
            loadUpdateSettings.running = true;
    }

    Component.onCompleted: Qt.callLater(loadSettingsIfShown)
    onPageShownChanged: if (pageShown) Qt.callLater(loadSettingsIfShown)

    // Written by the velora command (scripts/velora.py), also when the timer checks in the background
    readonly property string veloraStateDir: `${Quickshell.env("XDG_STATE_HOME") || `${FileUtils.trimFileProtocol(Directories.home)}/.local/state`}/velora`

    FileView {
        id: installationFile
        path: `${root.veloraStateDir}/gui-update.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const state = JSON.parse(text());
                if (state.status === "running" && !state.phase_version) {
                    // The status command also reads pacman's log for an older worker.
                    if (!root.installing && !readInstallation.running) readInstallation.running = true;
                } else {
                    root.applyInstallation(state);
                }
            } catch (error) {}
        }
    }

    Process {
        id: startInstallation
        command: [root.veloraCommand, "update", "--gui"]
        stderr: StdioCollector { onStreamFinished: { if (text.trim()) root.updateError = text.trim(); } }
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0) root.installation = ({ status: "failed" });
            installationFile.reload();
        }
    }

    Process {
        id: readInstallation
        running: true
        command: [root.veloraCommand, "update", "--gui-status"]
        stdout: StdioCollector {
            onStreamFinished: { try { root.applyInstallation(JSON.parse(text)); } catch (error) {} }
        }
    }

    Timer {
        interval: 3000
        repeat: true
        running: root.installing
        onTriggered: { if (!readInstallation.running) readInstallation.running = true; }
    }

    FileView {
        id: updateStateFile
        path: `${root.veloraStateDir}/update.json`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try { root.updateStatus = JSON.parse(text()); }
            catch (error) { root.updateStatus = ({ error: "Could not read update status" }); }
        }
    }

    Process {
        id: checkVeloraUpdates
        command: [root.veloraCommand, "update", "--check"]
        stderr: StdioCollector { onStreamFinished: root.updateError = text.trim() }
        onExited: (exitCode, exitStatus) => updateStateFile.reload()
    }

    Process {
        id: loadUpdateSettings
        command: [root.veloraCommand, "update-settings"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.updateSettings = JSON.parse(text); }
                catch (error) { root.updateError = "Could not read update preferences"; }
            }
        }
        stderr: StdioCollector { onStreamFinished: root.updateError = text.trim() }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && root.pageShown && root.updateSettings.automatic_checks && !checkVeloraUpdates.running && !root.installing)
                checkVeloraUpdates.running = true;
        }
    }

    Process {
        id: saveUpdateSettings
        stderr: StdioCollector { onStreamFinished: root.updateError = text.trim() }
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                loadUpdateSettings.running = true;
                root.updateStatus = ({});
            }
        }
    }

    component ActionButton: RippleButtonWithIcon {
        buttonRadius: Appearance.rounding.full
        colBackground: Appearance.colors.colSecondaryContainer
        colBackgroundHover: Appearance.colors.colSecondaryContainerHover
        colRipple: Appearance.colors.colSecondaryContainerActive
    }


    // Where Velora stands, and what can be done about it
    ContentSection {
        icon: "system_update"
        title: ""
        searchText: `${Translation.tr("Software Update")} ${Translation.tr("Check for updates")} ${Translation.tr("Install update")}`

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            spacing: 16

            Rectangle {
                Layout.alignment: Qt.AlignTop
                implicitWidth: 56
                implicitHeight: 56
                radius: 15
                color: Appearance.colors.colPrimaryContainer
                VeloraLogo {
                    anchors.centerIn: parent
                    size: 28
                    color: Appearance.colors.colOnPrimaryContainer
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: 3

                StyledText {
                    objectName: "updateStatusMessage"
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.installing ? root.installMessage()
                        : root.installation.status === "failed" ? Translation.tr("The update did not finish. You can retry it.")
                        : root.installation.status === "succeeded" && !root.updateStatus.available ? Translation.tr("Update installed.")
                        : checkVeloraUpdates.running ? Translation.tr("Checking for updates…")
                        : root.updateError || root.updateStatus.error ? Translation.tr("Couldn't check for updates")
                        : root.updateStatus.diverged ? Translation.tr("This installation has custom changes. Automatic updates are paused to preserve them.")
                        : root.localChangesBlockUpdate && root.updateStatus.available ? Translation.tr("Local changes were detected. Automatic updates are paused to preserve them.")
                        : root.needsFinish ? Translation.tr("Finish applying this update to your desktop.")
                        : root.updateStatus.available ? Translation.tr("An update is available.")
                        : root.updateStatus.checked_at ? Translation.tr("Velora is up to date.")
                        : Translation.tr("Run the Velora installer to enable update checks.")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnLayer2
                }
                StyledText { // Why the check failed
                    Layout.fillWidth: true
                    readonly property string reason: root.updateError || root.updateStatus.error || ""
                    visible: !checkVeloraUpdates.running && reason.length > 0
                    wrapMode: Text.Wrap
                    text: reason
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colError
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: !!root.updateStatus.current_version
                    wrapMode: Text.Wrap
                    text: [
                        `${Translation.tr("Installed")}: ${root.updateStatus.current_version ?? ""} (${(root.updateStatus.current ?? "").slice(0, 12)})`,
                        ...(root.updateStatus.available && !root.needsFinish ? [`${Translation.tr("Latest")}: ${root.updateStatus.latest_version ?? ""}`] : []),
                        ...(root.updateStatus.checked_at ? [`${Translation.tr("Checked")}: ${Qt.locale().toString(new Date(root.updateStatus.checked_at), "d MMM, " + Config.options.time.format)}`] : []),
                    ].join(" · ")
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    color: Appearance.colors.colSubtext
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: 12
            spacing: 8
            visible: root.installing || root.installation.status === "succeeded" || root.showUpdateDetails
            StyledIndeterminateProgressBar {
                Layout.fillWidth: true
                visible: root.installing
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.installing || root.installation.status === "succeeded"
                wrapMode: Text.Wrap
                text: root.installing ? root.installActivity() : Translation.tr("Reopen running applications to load their changes.")
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.showUpdateDetails
                wrapMode: Text.WrapAnywhere
                text: (root.installation.tail || []).join("\n") || root.installation.error || ""
                color: Appearance.colors.colSubtext
                font.pixelSize: Appearance.font.pixelSize.smaller
            }
        }

        Flow {
            Layout.fillWidth: true
            Layout.leftMargin: 12
            Layout.rightMargin: 12
            Layout.bottomMargin: 12
            spacing: 6
            ActionButton {
                objectName: "installUpdateButton"
                materialIcon: "download"
                mainText: root.needsFinish ? Translation.tr("Finish update")
                    : root.installation.status === "failed" ? Translation.tr("Retry update") : Translation.tr("Install update")
                visible: !!root.updateStatus.available || root.installation.status === "failed"
                enabled: !root.updateStatus.diverged && !root.localChangesBlockUpdate && !root.busy
                onClicked: root.installUpdate()
            }
            ActionButton {
                materialIcon: "refresh"
                mainText: Translation.tr("Check for updates")
                enabled: !root.busy
                onClicked: {
                    root.updateError = "";
                    checkVeloraUpdates.running = true;
                }
            }
            ActionButton {
                materialIcon: "description"
                mainText: root.showUpdateDetails ? Translation.tr("Hide details") : Translation.tr("Show details")
                visible: !!root.installation.status
                onClicked: root.showUpdateDetails = !root.showUpdateDetails
            }
            ActionButton {
                materialIcon: "open_in_new"
                mainText: Translation.tr("Release notes")
                visible: !!root.updateStatus.release_url
                onClicked: Qt.openUrlExternally(root.updateStatus.release_url)
            }
        }
    }

    ContentSection {
        icon: "update"
        title: Translation.tr("GitHub updates")
        description: Translation.tr("Check for new Velora versions and install them when you are ready.")

        ConfigSwitch {
            buttonIcon: "update"
            text: Translation.tr("Check for updates automatically")
            description: Translation.tr("Check on opening this page and every six hours in the background.")
            checked: root.updateSettings.automatic_checks ?? true
            autoToggle: false
            enabled: !root.busy
            onClicked: root.configureUpdates(["--automatic-checks", checked ? "off" : "on"])
        }

        ConfigSwitch {
            buttonIcon: "new_releases"
            text: Translation.tr("Use published GitHub releases")
            description: Translation.tr("Choose stable releases. Turn off to follow the latest changes on your tracked branch.")
            checked: root.updateSettings.channel === "release"
            autoToggle: false
            enabled: !root.busy
            onClicked: root.configureUpdates(["--channel", checked ? "branch" : "release"])
        }
    }

    OptionalComponentsSection { pageShown: root.pageShown; updateBusy: root.installing }
}
