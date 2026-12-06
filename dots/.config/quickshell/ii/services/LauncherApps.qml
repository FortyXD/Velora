pragma Singleton

import qs.modules.common
import QtQuick
import Quickshell

// Keep launcher pin order in the shell configuration so the menu and its editing controls see the
// same list.
Singleton {
    id: root

    function isPinned(appId) {
        return Config.options.launcher.pinnedApps.indexOf(appId) !== -1;
    }

    function setPinned(appId, pinned) {
        if (typeof appId !== "string" || !appId || typeof pinned !== "boolean") return false;
        if (root.isPinned(appId) !== pinned) {
            const apps = Config.options.launcher.pinnedApps;
            Config.options.launcher.pinnedApps = pinned ? apps.concat([appId]) : apps.filter(id => id !== appId);
        }
        return true;
    }

    function togglePin(appId) {
        root.setPinned(appId, !root.isPinned(appId));
    }

    function moveToFront(appId) {
        if (!root.isPinned(appId)) return;
        const pinnedApps = Config.options.launcher.pinnedApps;
        Config.options.launcher.pinnedApps = [appId].concat(pinnedApps.filter(id => id !== appId));
    }

    function moveLeft(appId) {
        const pinnedApps = Config.options.launcher.pinnedApps;
        const index = pinnedApps.indexOf(appId);
        if (index === -1 || index === 0) return;
        Config.options.launcher.pinnedApps = pinnedApps.slice(0, index - 1).concat([appId]).concat(pinnedApps[index - 1]).concat(pinnedApps.slice(index + 1));
    }

    function moveRight(appId) {
        const pinnedApps = Config.options.launcher.pinnedApps;
        const index = pinnedApps.indexOf(appId);
        if (index === -1 || index === pinnedApps.length - 1) return;
        Config.options.launcher.pinnedApps = pinnedApps.slice(0, index).concat(pinnedApps[index + 1]).concat([appId]).concat(pinnedApps.slice(index + 2));
    }
}
