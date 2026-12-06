pragma ComponentBehavior: Bound

import "."
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

/**
 * App library: every app in pages of icons over the blurred desktop, like Launchpad. Opens with four
 * fingers toward you or pinched together (following them, services/TouchpadGestures.qml),
 * Super+Shift+Space, or `qs ipc call appLibrary toggle`. Type to search; Enter opens the first app.
 */
Scope {
    id: root

    function launch(entry) {
        GlobalStates.appLibraryOpen = false;
        entry.execute();
    }

    GlobalShortcut {
        name: "appLibraryToggle"
        description: "Shows all apps"
        onPressed: GlobalStates.appLibraryOpen = !GlobalStates.appLibraryOpen
    }
    IpcHandler {
        target: "appLibrary"
        function toggle(): void {
            GlobalStates.appLibraryOpen = !GlobalStates.appLibraryOpen;
        }
        function open(): void {
            GlobalStates.appLibraryOpen = true;
        }
        function close(): void {
            GlobalStates.appLibraryOpen = false;
        }
    }
    // Only one fullscreen thing at a time
    Connections {
        target: GlobalStates
        function onOverviewOpenChanged() {
            if (GlobalStates.overviewOpen) GlobalStates.appLibraryOpen = false;
        }
        function onAppLibraryOpenChanged() {
            if (GlobalStates.appLibraryOpen) {
                GlobalStates.overviewOpen = false;
                GlobalStates.searchOpen = false;
            }
        }
        function onSearchOpenChanged() {
            if (GlobalStates.searchOpen) GlobalStates.appLibraryOpen = false;
        }
    }

    // The sections, by freedesktop.org categories
    readonly property var sections: [
        { "name": Translation.tr("All apps"), "icon": "apps", "categories": [] },
        { "name": Translation.tr("Internet"), "icon": "language", "categories": ["Network", "WebBrowser", "Email", "Chat"] },
        { "name": Translation.tr("Office"), "icon": "description", "categories": ["Office", "TextEditor", "Education"] },
        { "name": Translation.tr("Graphics"), "icon": "brush", "categories": ["Graphics", "Photography"] },
        { "name": Translation.tr("Media"), "icon": "play_circle", "categories": ["AudioVideo", "Audio", "Video", "Music"] },
        { "name": Translation.tr("Development"), "icon": "code", "categories": ["Development", "IDE"] },
        { "name": Translation.tr("Games"), "icon": "sports_esports", "categories": ["Game"] },
        { "name": Translation.tr("System"), "icon": "settings", "categories": ["System", "Settings", "Utility", "Monitor"] },
    ]

    // Out at all: then it's shown on the screen it opened on, and stays there
    readonly property bool showing: TouchpadGestures.library.presenting
    property var screen: null
    onShowingChanged: {
        if (!root.showing) return;
        root.screen = Quickshell.screens.find(screen => screen.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
        window.capture();
    }

    // Built once and kept: building seventy icons in the middle of a swipe made it stutter
    PanelWindow {
        id: window
        Binding { target: TouchpadGestures.library; property: "frameWindow"; value: window.contentItem.Window.window }
        visible: root.showing
        screen: root.screen ?? Quickshell.screens[0]
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "quickshell:appLibrary"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: GlobalStates.appLibraryOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        mask: Region { item: GlobalStates.appLibraryOpen ? window.contentItem : null }
        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        readonly property real shown: TouchpadGestures.library.progress
        property int section: 0
        property string query: ""
        readonly property var apps: {
            const list = window.query.length > 0 ? AppSearch.fuzzyQuery(window.query)
                : AppSearch.list.filter(entry => !entry.noDisplay).sort((a, b) => a.name.localeCompare(b.name));
            const categories = root.sections[window.section].categories;
            return categories.length === 0 || window.query.length > 0 ? list
                : list.filter(entry => (entry.categories ?? []).some(category => categories.includes(category)));
        }
        onAppsChanged: if (pager) pager.goTo(0, false)

        // Capture once, then fade in the cached, half-resolution blur with the gesture.
        function capture() {
            backdrop.captureFrame();
        }
        ScreencopyView {
            id: backdrop
            width: blurredBackdrop.width
            height: blurredBackdrop.height
            captureSource: window.screen
            live: false
            visible: false
        }
        MultiEffect {
            id: blurredBackdrop
            width: Math.ceil(parent.width / 2)
            height: Math.ceil(parent.height / 2)
            transformOrigin: Item.TopLeft
            scale: 2
            source: backdrop
            visible: backdrop.hasContent
            opacity: window.shown
            layer.enabled: true
            layer.smooth: true
            autoPaddingEnabled: false
            blurEnabled: true
            blurMax: 32
            blur: 1
            brightness: -0.18
            saturation: -0.15
        }
        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colLayer0
            opacity: 0.38 * window.shown
        }

        // A click on empty space closes it
        MouseArea {
            anchors.fill: parent
            onClicked: GlobalStates.appLibraryOpen = false
        }

        Item {
            id: content
            // A hidden layer has no configured size yet. Lay out its first page before it maps.
            width: window.screen?.width ?? window.width
            height: window.screen?.height ?? window.height
            opacity: window.shown
            scale: TouchpadGestures.library.scale
            transform: Translate {
                x: TouchpadGestures.library.offsetX * Math.min(320, window.width * 0.4)
                y: TouchpadGestures.library.offsetY * Math.min(320, window.height * 0.4)
            }
            focus: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    if (window.query.length > 0) search.text = "";
                    else GlobalStates.appLibraryOpen = false;
                } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    if (window.apps.length > 0) root.launch(window.apps[0]);
                } else if (event.key === Qt.Key_PageDown || (event.key === Qt.Key_Right && search.text.length === 0)) {
                    pager.flip(1);
                } else if (event.key === Qt.Key_PageUp || (event.key === Qt.Key_Left && search.text.length === 0)) {
                    pager.flip(-1);
                } else if (event.text.length > 0 && !search.activeFocus) {
                    search.forceActiveFocus();
                    search.text += event.text;
                } else {
                    return;
                }
                event.accepted = true;
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: Math.round(content.height * 0.07)
                anchors.bottomMargin: Math.round(content.height * 0.05)
                spacing: 18

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: Math.min(520, content.width * 0.5)
                    implicitHeight: 46
                    radius: height / 2
                    color: Appearance.colors.colLayer1
                    border.width: search.activeFocus ? 2 : 1
                    border.color: search.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 16
                        anchors.rightMargin: 16
                        spacing: 10
                        MaterialSymbol {
                            text: "search"
                            iconSize: Appearance.font.pixelSize.huge
                            color: Appearance.colors.colSubtext
                        }
                        TextInput {
                            id: search
                            Layout.fillWidth: true
                            color: Appearance.colors.colOnLayer1
                            font.family: Appearance.font.family.main
                            font.pixelSize: Appearance.font.pixelSize.normal
                            clip: true
                            onTextChanged: window.query = text
                            Keys.forwardTo: [content]
                            StyledText {
                                visible: search.text.length === 0
                                text: Translation.tr("Search apps")
                                color: Appearance.colors.colSubtext
                                font.pixelSize: Appearance.font.pixelSize.normal
                            }
                        }
                    }
                }

                // Sections
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    visible: window.query.length === 0
                    spacing: 6
                    Repeater {
                        model: root.sections
                        delegate: RippleButton {
                            id: chip
                            required property var modelData
                            required property int index
                            toggled: window.section === chip.index
                            implicitHeight: 34
                            implicitWidth: chipRow.implicitWidth + 24
                            buttonRadius: height / 2
                            colBackground: Appearance.colors.colLayer1
                            colBackgroundToggled: Appearance.colors.colSecondaryContainer
                            colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                            onClicked: window.section = chip.index
                            contentItem: RowLayout {
                                id: chipRow
                                spacing: 6
                                MaterialSymbol {
                                    Layout.leftMargin: 12
                                    text: chip.modelData.icon
                                    iconSize: Appearance.font.pixelSize.normal
                                    color: chip.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                }
                                StyledText {
                                    Layout.rightMargin: 12
                                    text: chip.modelData.name
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    color: chip.toggled ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer1
                                }
                            }
                        }
                    }
                }

                // Pages of icons
                ListView {
                    id: pages
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: content.width * 0.08
                    Layout.rightMargin: content.width * 0.08
                    orientation: ListView.Horizontal
                    snapMode: ListView.SnapOneItem
                    interactive: !pager.tracking
                    currentIndex: -1
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    readonly property real cell: 128
                    readonly property int columns: Math.max(1, Math.floor(width / cell))
                    readonly property int rows: Math.max(1, Math.floor(height / (cell + 8)))
                    readonly property int perPage: columns * rows
                    model: Math.max(1, Math.ceil(window.apps.length / perPage))

                    delegate: Item {
                        id: page
                        required property int index
                        width: pages.width
                        height: pages.height

                        Grid {
                            anchors.centerIn: parent
                            columns: pages.columns
                            Repeater {
                                model: window.apps.slice(page.index * pages.perPage, (page.index + 1) * pages.perPage)
                                delegate: Item {
                                    id: tile
                                    required property var modelData
                                    width: pages.cell
                                    height: pages.cell + 8

                                    T.AbstractButton {
                                        id: tileButton
                                        anchors.fill: parent
                                        anchors.margins: 4
                                        hoverEnabled: true
                                        text: tile.modelData.name
                                        background: Rectangle {
                                            radius: Appearance.rounding.normal
                                            color: tileButton.down ? Appearance.colors.colLayer1Active
                                                : tileButton.hovered || tileButton.visualFocus ? Appearance.colors.colLayer1Hover : "transparent"
                                        }
                                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                                        onClicked: root.launch(tile.modelData)
                                        TapHandler {
                                            acceptedButtons: Qt.RightButton
                                            onTapped: tileButton.openMenu()
                                        }
                                        function openMenu() {
                                            const appId = tile.modelData.id;
                                            const point = tileButton.mapToItem(null, tileButton.width / 2, tileButton.height / 2);
                                            tileMenu.openAt(tileButton.QsWindow.window, point.x, point.y, [
                                                { "text": Translation.tr("Open"), "icon": "open_in_new", "action": () => root.launch(tile.modelData) },
                                                { "text": TaskbarApps.isPinned(appId) ? Translation.tr("Unpin from the taskbar") : Translation.tr("Pin to the taskbar"),
                                                  "icon": "keep", "action": () => TaskbarApps.togglePin(appId) },
                                            ]);
                                        }
                                        contentItem: ColumnLayout {
                                            spacing: 8
                                            AppIcon {
                                                Layout.alignment: Qt.AlignHCenter
                                                Layout.topMargin: 10
                                                Layout.preferredWidth: 64
                                                Layout.preferredHeight: 64
                                                icon: tile.modelData.icon
                                                desktopId: tile.modelData.id
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.leftMargin: 6
                                                Layout.rightMargin: 6
                                                text: tileButton.text
                                                renderType: Text.NativeRendering
                                                verticalAlignment: Text.AlignVCenter
                                                horizontalAlignment: Text.AlignHCenter
                                                elide: Text.ElideRight
                                                color: Appearance.colors.colOnLayer0
                                                font.family: Appearance.font.family.main
                                                font.variableAxes: Appearance.font.variableAxes.main
                                                font.pixelSize: Appearance.font.pixelSize.small
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Which page
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    visible: pages.count > 1
                    spacing: 8
                    Repeater {
                        model: pages.count
                        delegate: Rectangle {
                            required property int index
                            width: index === pager.currentPage ? 22 : 8
                            height: 8
                            radius: 4
                            color: index === pager.currentPage ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                            Behavior on width {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: pager.goTo(parent.index)
                            }
                        }
                    }
                }
            }
        }
        PageScrollArea {
            id: pager
            anchors.fill: parent
            enabled: GlobalStates.appLibraryOpen
            view: pages
            settleDuration: Appearance.scaledDuration(220)
        }
        ContextMenuPopup {
            id: tileMenu
        }
    }
}
