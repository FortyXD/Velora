import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import Qt.labs.synchronizer
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: overviewScope
    property bool dontAutoCancelSearch: false
    // Whether the overview is allowed to react to a focus dismissal right now
    property bool dismissArmed: false

    PanelWindow {
        id: panelWindow
        Binding { target: TouchpadGestures.overview; property: "frameWindow"; value: panelWindow.contentItem.Window.window }
        property string searchingText: ""
        readonly property HyprlandMonitor monitor: Hyprland.monitorFor(panelWindow.screen)
        property bool monitorIsFocused: (Hyprland.focusedMonitor?.id == monitor?.id)
        visible: TouchpadGestures.overview.presenting
        onVisibleChanged: if (visible) {
            screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            if (!GlobalStates.overviewOpen && searchingText && !overviewScope.dontAutoCancelSearch)
                searchWidget.cancelSearch();
        }

        WlrLayershell.namespace: "quickshell:overview"
        WlrLayershell.layer: WlrLayer.Top
        // GlobalFocusGrab gives the search field keyboard focus once the gesture commits.
        WlrLayershell.keyboardFocus: GlobalStates.overviewOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"

        mask: Region {
            item: GlobalStates.overviewOpen ? columnLayout : null
        }

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Connections {
            target: GlobalStates
            function onOverviewOpenChanged() {
                if (!GlobalStates.overviewOpen) {
                    searchWidget.disableExpandAnimation();
                    overviewScope.dontAutoCancelSearch = false;
                    overviewScope.dismissArmed = false;
                    dismissArm.stop();
                    GlobalFocusGrab.removeDismissable(panelWindow);
                } else {
                    if (!overviewScope.dontAutoCancelSearch) {
                        searchWidget.cancelSearch();
                    }
                    if (!Assistant.panelOpen) Qt.callLater(searchWidget.focusSearchInput);
                    dismissArm.restart();
                }
            }
        }

        // Hyprland shuffles focus while the panel is still being revealed: the sidebar drops its
        // keyboard focus in the same tick the overview takes it, and the search field is focused
        // one tick later. Registering the dismissable immediately turned that internal move into
        // a dismissal, so a four-finger swipe up opened the overview and closed it again. The
        // grace period is the same one modules/ii/overlay/Overlay.qml uses for its grab.
        Timer {
            id: dismissArm
            interval: Appearance.animation.elementMoveFast.duration
            onTriggered: {
                if (!GlobalStates.overviewOpen) return;
                GlobalFocusGrab.addDismissable(panelWindow);
                overviewScope.dismissArmed = true;
            }
        }

        Connections {
            target: GlobalFocusGrab
            function onDismissed() {
                if (!overviewScope.dismissArmed) {
                    // The reveal is not over; grab again once the panel settles.
                    if (GlobalStates.overviewOpen) dismissArm.restart();
                    return;
                }
                GlobalStates.overviewOpen = false;
            }
        }
        implicitWidth: columnLayout.implicitWidth
        implicitHeight: columnLayout.implicitHeight

        function setSearchingText(text) {
            searchWidget.setSearchingText(text);
            searchWidget.focusFirstItem();
        }

        Column {
            id: columnLayout
            opacity: TouchpadGestures.overview.progress
            scale: TouchpadGestures.overview.scale
            transformOrigin: Item.Top
            transform: Translate {
                x: TouchpadGestures.overview.offsetX * Math.min(320, panelWindow.width * 0.4)
                y: TouchpadGestures.overview.offsetY * Math.min(320, panelWindow.height * 0.4)
            }
            anchors {
                horizontalCenter: parent.horizontalCenter
                top: parent.top
            }
            spacing: -8

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    GlobalStates.overviewOpen = false;
                } else if (event.key === Qt.Key_Left) {
                    if (!panelWindow.searchingText)
                        TouchpadGestures.leaveOverview(`hl.dsp.focus({ workspace = "r-1" })`);
                } else if (event.key === Qt.Key_Right) {
                    if (!panelWindow.searchingText)
                        TouchpadGestures.leaveOverview(`hl.dsp.focus({ workspace = "r+1" })`);
                }
            }

            SearchWidget {
                id: searchWidget
                anchors.horizontalCenter: parent.horizontalCenter
                Synchronizer on searchingText {
                    property alias source: panelWindow.searchingText
                }
            }

            Loader {
                id: overviewLoader
                anchors.horizontalCenter: parent.horizontalCenter
                // Build the workspace tiles between gestures. Hidden thumbnails release their captures.
                active: !!panelWindow.screen && (Config?.options.overview.enable ?? true)
                asynchronous: true
                sourceComponent: OverviewWidget {
                    screen: panelWindow.screen
                    visible: panelWindow.searchingText === "" && !Assistant.panelOpen
                }
            }
        }
    }

    function toggleClipboard() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        panelWindow.setSearchingText(Config.options.search.prefix.clipboard);
        GlobalStates.overviewOpen = true;
    }

    function toggleEmojis() {
        if (GlobalStates.overviewOpen && overviewScope.dontAutoCancelSearch) {
            GlobalStates.overviewOpen = false;
            return;
        }
        overviewScope.dontAutoCancelSearch = true;
        panelWindow.setSearchingText(Config.options.search.prefix.emojis);
        GlobalStates.overviewOpen = true;
    }

    IpcHandler {
        target: "search"

        function toggle() {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function workspacesToggle() {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
        function close() {
            GlobalStates.overviewOpen = false;
        }
        function open() {
            GlobalStates.overviewOpen = true;
        }
        function toggleReleaseInterrupt() {
            GlobalStates.superReleaseMightTrigger = false;
        }
        function clipboardToggle() {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "searchToggle"
        description: "Toggles search on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesClose"
        description: "Closes overview on press"

        onPressed: {
            GlobalStates.overviewOpen = false;
        }
    }
    GlobalShortcut {
        name: "overviewWorkspacesToggle"
        description: "Toggles overview on press"

        onPressed: {
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleRelease"
        description: "Toggles search on release"

        onPressed: {
            GlobalStates.superReleaseMightTrigger = true;
        }

        onReleased: {
            if (!GlobalStates.superReleaseMightTrigger) {
                GlobalStates.superReleaseMightTrigger = true;
                return;
            }
            GlobalStates.overviewOpen = !GlobalStates.overviewOpen;
        }
    }
    GlobalShortcut {
        name: "searchToggleReleaseInterrupt"
        description: "Interrupts possibility of search being toggled on release. " + "This is necessary because GlobalShortcut.onReleased in quickshell triggers whether or not you press something else while holding the key. " + "To make sure this works consistently, use binditn = MODKEYS, catchall in an automatically triggered submap that includes everything."

        onPressed: {
            GlobalStates.superReleaseMightTrigger = false;
        }
    }
    GlobalShortcut {
        name: "overviewClipboardToggle"
        description: "Toggle clipboard query on overview widget"

        onPressed: {
            overviewScope.toggleClipboard();
        }
    }

    GlobalShortcut {
        name: "overviewEmojiToggle"
        description: "Toggle emoji query on overview widget"

        onPressed: {
            overviewScope.toggleEmojis();
        }
    }
}
