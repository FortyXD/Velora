pragma Singleton
import Quickshell
import qs.modules.common

// Session-menu actions and shortcuts share these commands. Inspect their systemctl or loginctl
// invocation when a power action fails.
Singleton {
    id: root

    function changePassword() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.changePassword}`]);
    }

    function lock() {
        Quickshell.execDetached(["loginctl", "lock-session"]);
    }

    function suspend() {
        Quickshell.execDetached(["bash", "-c", "systemctl suspend || loginctl suspend"]);
    }

    function logout() {
        Quickshell.execDetached(["pkill", "-i", "Hyprland"]);
    }

    function launchTaskManager() {
        Quickshell.execDetached(["bash", "-c", `${Config.options.apps.taskManager}`]);
    }

    function hibernate() {
        Quickshell.execDetached(["bash", "-c", `systemctl hibernate || loginctl hibernate`]);
    }

    function poweroff() {
        Quickshell.execDetached(["systemctl", "--check-inhibitors=yes", "poweroff"]);
    }

    function reboot() {
        Quickshell.execDetached(["systemctl", "--check-inhibitors=yes", "reboot"]);
    }

    function rebootToFirmware() {
        Quickshell.execDetached(["systemctl", "--check-inhibitors=yes", "--firmware-setup", "reboot"]);
    }
}
