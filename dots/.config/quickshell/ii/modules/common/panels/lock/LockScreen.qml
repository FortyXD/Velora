pragma ComponentBehavior: Bound
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: root

    required property Component lockSurface
    property alias context: lockContext
    property Component sessionLockSurface: WlSessionLockSurface {
        id: sessionLockSurface
        color: Appearance.m3colors.m3surface
        Loader {
            active: GlobalStates.screenLocked
            anchors.fill: parent
            opacity: active ? 1 : 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
            sourceComponent: root.lockSurface
            onLoaded: if (item.hasOwnProperty("screenName")) item.screenName = sessionLockSurface.screen?.name ?? ""
        }
    }

    Process {
        id: unlockKeyringProc
        onExited: (exitCode, exitStatus) => {
            KeyringStorage.fetchKeyringData();
        }
    }
    function unlockKeyring() {
        unlockKeyringProc.exec({
            environment: ({
                "UNLOCK_PASSWORD": lockContext.currentText
            }),
            command: [Quickshell.shellPath("scripts/helper"), "keyring", "unlock"]
        })
    }

    // Passwords are typed on the first layout, whatever each keyboard was left on.
    // Every keyboard keeps its own layout in Hyprland, so remember each one for unlock.
    property var savedLayouts: ({})

    Process {
        id: layoutSaveProc
        command: ["hyprctl", "-j", "devices"]
        stdout: StdioCollector {
            id: layoutSaveCollector
            onStreamFinished: {
                const saved = {};
                try {
                    for (const keyboard of JSON.parse(layoutSaveCollector.text).keyboards) {
                        if (keyboard.active_layout_index > 0) saved[keyboard.name] = keyboard.active_layout_index;
                    }
                } catch (e) {}
                root.savedLayouts = saved;
                Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "0"]);
            }
        }
    }

    function restoreLayouts() {
        const commands = Object.keys(root.savedLayouts).map(name =>
            `hyprctl switchxkblayout '${StringUtils.shellSingleQuoteEscape(name)}' ${root.savedLayouts[name]}`);
        root.savedLayouts = {};
        if (commands.length > 0) Quickshell.execDetached(["bash", "-c", commands.join("; ")]);
    }

    // This stores all the information shared between the lock surfaces on each screen.
    // https://github.com/quickshell-mirror/quickshell-examples/tree/master/lockscreen
    LockContext {
        id: lockContext

        Connections {
            target: GlobalStates
            function onScreenLockedChanged() {
                if (GlobalStates.screenLocked) {
                    lockContext.reset();
                    lockContext.tryFingerUnlock();
                    layoutSaveProc.running = true;
                    lockContext.refreshKeyboardState();
                } else {
                    root.restoreLayouts();
                }
            }
        }

        onUnlocked: (targetAction) => {
            // Perform the target action if it's not just unlocking
            if (targetAction == LockContext.ActionEnum.Poweroff) {
                Session.poweroff();
                return;
            } else if (targetAction == LockContext.ActionEnum.Reboot) {
                Session.reboot();
                return;
            }

            // Unlock the keyring if configured to do so
            if (Config.options.lock.security.unlockKeyring) root.unlockKeyring(); // Async

            // The parts of the lock screen fly apart first (lock.animations), then the screen unlocks
            if (Config.options.lock.animations !== "none" && Config.options.panelFamily === "velora" && !GlobalStates.lockExiting) {
                GlobalStates.lockExiting = true;
                exitTimer.restart();
                return;
            }
            root.finishUnlock();
        }
    }

    Timer {
        id: exitTimer
        // Must match LockElementHost.exitAnim, which scales with the motion speed
        interval: Appearance.scaledDuration(Config.options.lock.animations === "full" ? 300 : 180)
        onTriggered: root.finishUnlock()
    }

    function finishUnlock() {
        // Unlock the screen before exiting, or the compositor will display a
        // fallback lock you can't interact with.
        GlobalStates.screenLocked = false;

        // Refocus last focused window on unlock (hack)
        Quickshell.execDetached(["bash", "-c", `sleep 0.2; hyprctl --batch "dispatch hl.dsp.focus({ last = true })"`])

        // Reset
        lockContext.reset();

        // Post-unlock actions
        if (lockContext.alsoInhibitIdle) {
            lockContext.alsoInhibitIdle = false;
            Idle.toggleInhibit(true);
        }
    }

    WlSessionLock {
        id: lock
        locked: GlobalStates.screenLocked
        surface: root.sessionLockSurface
        onSecureStateChanged: if (secure) {
            Quickshell.execDetached([Quickshell.shellPath("scripts/helper"), "lock-recovery", String(Quickshell.processId)]);
        }
    }

    function lock() {
        if (Config.options.lock.useHyprlock) {
            Quickshell.execDetached(["bash", "-c", "pidof hyprlock || hyprlock"]);
            return;
        }
        GlobalStates.screenLocked = true;
    }

    IpcHandler {
        target: "lock"

        function activate(): void {
            root.lock();
        }
        function focus(): void {
            lockContext.shouldReFocus();
        }
        // A shell reload while locked drops the lock surface, so tools check this before reloading
        function isLocked(): bool {
            return GlobalStates.screenLocked;
        }
    }

    GlobalShortcut {
        name: "lock"
        description: "Locks the screen"

        onPressed: {
            root.lock()
        }
    }

    GlobalShortcut {
        name: "lockFocus"
        description: "Re-focuses the lock screen. This is because Hyprland after waking up for whatever reason"
            + "decides to keyboard-unfocus the lock screen"

        onPressed: {
            lockContext.shouldReFocus();
        }
    }

    function initIfReady() {
        if (!Config.ready || !Persistent.ready) return;
        if (Config.options.lock.launchOnStartup && Persistent.isNewHyprlandInstance) {
            root.lock();
        } else {
            KeyringStorage.fetchKeyringData();
        }
    }
    Connections {
        target: Config
        function onReadyChanged() {
            root.initIfReady();
        }
    }
    Connections {
        target: Persistent
        function onReadyChanged() {
            root.initIfReady();
        }
    }
}
