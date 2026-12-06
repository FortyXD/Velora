pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import Quickshell
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentPage {
    id: root
    maxContentWidth: 1050
    fitToWindow: true
    topContentPadding: 8
    property string chosenScreen: ""
    property string selectedUid: ""
    property bool galleryOpen: true
    readonly property var screens: Quickshell.screens.map((screen, index) => {
        const monitor = HyprlandData.monitors.find(item => screen.name
            ? item.name === screen.name : item.x === screen.x && item.y === screen.y);
        return {
            name: screen.name || monitor?.name || (Quickshell.screens.length === 1 ? "*" : "screen-" + (index + 1)),
            label: screen.name || monitor?.name || Translation.tr("Screen %1").arg(index + 1),
            x: monitor?.x ?? screen.x, y: monitor?.y ?? screen.y,
            width: Math.max(1, screen.width), height: Math.max(1, screen.height),
            reserved: monitor?.reserved ?? null
        };
    })
    readonly property var output: screens.find(screen => screen.name === chosenScreen) ?? screens[0] ?? null
    readonly property bool sharedLayout: DesktopWidgets.sharedLayout
    readonly property var mapOutputs: sharedLayout && output ? [output] : screens
    readonly property string screenName: output?.name ?? ""
    readonly property var records: DesktopWidgets.itemsForScreen(screenName)
    readonly property var disconnected: sharedLayout ? [] : DesktopWidgets.allItems.filter(item =>
        item.screen !== "*" && !root.screens.some(screen => screen.name === item.screen))
    readonly property var selected: DesktopWidgets.allItems.find(item => item.uid === selectedUid) ?? null
    readonly property bool browsing: galleryOpen || selected === null
    readonly property bool canNavigateBack: !browsing || map.enlarged
    navigationTrail: !browsing ? [{key: root.selectedUid, title: root.displayName(root.selected)}] : []

    function entryFor(type) { return DesktopWidgets.catalog.find(entry => entry.type === type); }
    function displayName(record) {
        const name = root.entryFor(record.type)?.name ?? record.type;
        const personal = record.type === "fileShelf" || record.type === "folder" ? DesktopWidgets.personalFor(record.uid) : null;
        const label = personal?.title || (record.type === "note" || record.type === "countdown" ? DesktopWidgets.optionsFor(record)?.title : "");
        if (label) return name + " · " + label;
        const same = root.records.filter(other => other.type === record.type);
        return same.length > 1 ? name + " · " + (same.findIndex(other => other.uid === record.uid) + 1) : name;
    }
    function showCatalog(filter) {
        controls.stopScroll();
        controls.contentY = 0;
        root.galleryOpen = true;
        root.selectedUid = "";
        catalog.query = filter ?? "";
    }
    function select(uid, screen) {
        if (root.selectedUid !== uid || root.galleryOpen) {
            controls.stopScroll();
            controls.contentY = 0;
        }
        const item = DesktopWidgets.allItems.find(other => other.uid === uid);
        if (screen) root.chosenScreen = screen;
        else if (item && item.screen !== "*") root.chosenScreen = item.screen;
        root.galleryOpen = false;
        root.selectedUid = uid;
    }
    function pickScreen(name) {
        root.chosenScreen = name;
        if (!root.sharedLayout && !root.records.some(record => record.uid === root.selectedUid)) root.selectedUid = "";
    }
    onSharedLayoutChanged: Qt.callLater(restoreSelection)
    function restoreSelection() {
        if (selectedUid && !records.some(record => record.uid === selectedUid)) showCatalog("");
    }
    function add(type, x, y, screen = root.screenName || "*") {
        const uid = DesktopWidgets.add(type, screen, x, y);
        if (!uid) return;
        map.remember(uid, screen);
        root.select(uid, screen);
    }
    function duplicate(screen) {
        if (!root.selected) return;
        const uid = DesktopWidgets.duplicate(root.selectedUid, screen);
        if (!uid) return;
        map.remember(uid, screen);
        root.select(uid, screen);
    }
    function move(uid, screen, x, y, from = root.screenName) {
        DesktopWidgets.move(uid, screen, Math.round(x), Math.round(y), from);
        root.select(uid, screen);
    }
    function removeWidget(uid, screen) {
        if (root.selectedUid === uid) root.showCatalog("");
        DesktopWidgets.remove(uid, screen);
    }
    function moveTo(screen) {
        if (!root.selected) return;
        const source = root.selected.screen === "*" ? root.screenName : root.selected.screen;
        const target = map.frameFor(screen);
        const area = target?.workArea;
        const size = DesktopWidgets.extent(root.selected);
        let x = root.selected.x, y = root.selected.y;
        if (area) {
            x = Math.max(area.x, Math.min(x, area.x + area.width - size.width));
            y = Math.max(area.y, Math.min(y, area.y + area.height - size.height));
        }
        map.remember(root.selectedUid, screen);
        root.move(root.selectedUid, screen, x, y, source);
    }
    function navigateBack() {
        if (map.enlarged) map.enlarged = false;
        else root.showCatalog("");
    }
    function navigateToSection(section) {
        if (!section) { root.navigateBack(); return; }
        if (section === "catalog" || section.startsWith("catalog:")) {
            map.enlarged = false;
            if (section.startsWith("catalog:")) root.chosenScreen = section.slice(8);
            root.showCatalog("");
            return;
        }
        root.select(section);
    }
    function resolveSearchItem(item) {
        if (!item.searchWidgetType) return item;
        const type = item.searchWidgetType;
        const existing = root.selected?.type === type ? root.selected
            : root.records.find(record => record.type === type) ?? DesktopWidgets.allItems.find(record => record.type === type);
        if (!existing) {
            root.showCatalog(root.entryFor(type)?.name ?? "");
            return catalog.tileFor(type) ?? catalog;
        }
        root.select(existing.uid);
        const queue = [inspector];
        while (queue.length) {
            const node = queue.shift();
            if (!node.visible) continue;
            if (node.settingsSearchable && [node.title, node.label, node.text].includes(item.title)) return node;
            for (const child of node.children ?? []) queue.push(child);
        }
        return inspector;
    }

    component InstanceChip: SettingsAction {
        id: chip
        required property var record
        readonly property bool chosen: root.selectedUid === record.uid
        readonly property string name: root.displayName(record)
        text: name
        implicitWidth: Math.min(250, Math.ceil(chipLabel.implicitWidth + 44))
        implicitHeight: 34
        buttonRadius: Appearance.rounding.full
        colBackground: chosen ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2
        colBackgroundHover: chosen ? Appearance.colors.colSecondaryContainerHover : Appearance.colors.colLayer2Hover
        onClicked: root.select(record.uid)
        contentItem: RowLayout {
            spacing: 5
            MaterialSymbol {
                text: chip.chosen ? "check" : root.entryFor(chip.record.type)?.icon ?? "widgets"
                iconSize: 16
                color: chip.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
            }
            StyledText {
                id: chipLabel
                Layout.fillWidth: true
                text: chip.name
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: Appearance.font.pixelSize.small
                color: chip.chosen ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
            }
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        spacing: 8
        Flow {
            Layout.fillWidth: true
            spacing: 6
            RippleButtonWithIcon {
                objectName: "enlargeDesktopWidgetMap"
                materialIcon: map.enlarged ? "zoom_in_map" : "zoom_out_map"
                mainText: map.enlarged ? Translation.tr("Collapse preview") : Translation.tr("Enlarge screen preview")
                focusPolicy: Qt.StrongFocus
                Accessible.name: mainText
                onClicked: map.enlarged = !map.enlarged
            }
            RippleButtonWithIcon {
                id: arrange
                materialIcon: "open_with"
                mainText: Translation.tr("Arrange on desktop")
                focusPolicy: Qt.StrongFocus
                Accessible.name: mainText
                onClicked: {
                    Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "desktopWidgetsEditor", "arrange", root.screenName]);
                    root.Window.window?.showMinimized();
                }
            }
            SettingsAction {
                id: sharing
                objectName: "sharedDesktopWidgetLayout"
                text: Translation.tr("Same widgets on all screens")
                Accessible.role: Accessible.CheckBox
                Accessible.checkable: true
                Accessible.checked: root.sharedLayout
                implicitHeight: arrange.implicitHeight
                horizontalPadding: 10
                buttonRadius: Appearance.rounding.small
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                rippleEnabled: map.motionDuration > 0
                onClicked: DesktopWidgets.setSharedLayout(!root.sharedLayout, root.screenName)
                contentItem: RowLayout {
                    spacing: 8
                    Rectangle {
                        id: track
                        implicitWidth: 30
                        implicitHeight: 18
                        radius: height / 2
                        color: root.sharedLayout ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2Base
                        border.color: root.sharedLayout ? Appearance.colors.colSecondary : Appearance.colors.colOutline
                        Rectangle {
                            width: 12; height: width; radius: width / 2
                            anchors.verticalCenter: parent.verticalCenter
                            x: root.sharedLayout ? track.width-width-3 : 3
                            color: root.sharedLayout ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOutline
                            Behavior on x { NumberAnimation { duration: map.motionDuration; easing.type: Easing.OutCubic } }
                        }
                    }
                    StyledText {
                        text: sharing.text
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer2
                    }
                }
            }
        }

        WidgetLayoutMap {
            id: map
            objectName: "desktopWidgetMap"
            // Reserve room for the first catalog row, including when the window is short.
            readonly property real pinnedHeight: Math.min(implicitHeight, Math.max(88,
                Math.min(root.height * (enlarged ? 0.68 : root.screens.length > 1 ? 0.54 : 0.32),
                    root.height - (enlarged ? 220 : 300))))
            Layout.preferredHeight: pinnedHeight
            Layout.minimumHeight: pinnedHeight
            Layout.maximumHeight: pinnedHeight
            outputs: root.mapOutputs
            physicalOutputs: root.screens
            sharedLayout: root.sharedLayout
            selectedScreen: root.screenName
            selectedUid: root.selectedUid
            pageShown: root.pageShown
            onRemoved: (uid, name) => root.removeWidget(uid, name)
            onScreenPicked: name => root.pickScreen(name)
            onSelected: (uid, name) => root.select(uid, name)
            onMoved: (uid, name, x, y, sourceScreen) => root.move(uid, name, x, y, sourceScreen)
            onAdded: (type, name, x, y) => root.add(type, x, y, name)
        }
        RowLayout {
            objectName: "desktopWidgetNavigation"
            visible: root.records.length > 0 || !root.browsing
            Layout.fillWidth: true
            spacing: 8
            ChoiceDropdown {
                objectName: "desktopWidgetSelector"
                visible: root.records.length > 0
                maximumWidth: 360
                options: root.records.map(record => ({value: record.uid, displayName: root.displayName(record),
                    icon: root.entryFor(record.type)?.icon ?? "widgets"}))
                currentValue: root.selectedUid
                placeholderText: Translation.tr("Choose widget")
                Accessible.name: placeholderText
                Accessible.description: displayText
                onSelected: uid => root.select(uid)
            }
            Item { Layout.fillWidth: true }
            RippleButtonWithIcon {
                objectName: "backToWidgetCatalog"
                visible: !root.browsing
                materialIcon: "arrow_back"
                mainText: Translation.tr("Widget catalog")
                focusPolicy: Qt.StrongFocus
                Accessible.name: mainText
                onClicked: root.showCatalog("")
            }
        }

        SettingsScrollPane {
            id: controls
            objectName: "desktopWidgetControls"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            Layout.topMargin: 4
            bottomPadding: 14
            spacing: 14
            WidgetCatalog {
                id: catalog
                objectName: "desktopWidgetCatalog"
                visible: root.browsing
                dragSurface: root.Window.window?.contentItem ?? root.contentItem
                onAddRequested: type => root.add(type, -1, -1)
            }

            ColumnLayout {
                id: inspector
                visible: !root.browsing
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignTop
                spacing: 12
                WidgetAppearanceOptions { Layout.fillWidth: true; uid: root.selectedUid }
                Loader {
                    id: optionsLoader
                    Layout.fillWidth: true
                    readonly property string currentUid: root.selected?.uid ?? ""
                    function open() {
                        if (!root.selected || !root.pageShown) { source = ""; return; }
                        const type = root.selected.type;
                        const target = type === "fileShelf" || type === "folder" ? "WidgetFileOptions.qml" : "WidgetInstanceOptions.qml";
                        setSource("", {});
                        setSource(Qt.resolvedUrl(target), {uid: root.selectedUid, widgetType: type});
                    }
                    onCurrentUidChanged: open()
                    Connections {
                        target: root
                        function onPageShownChanged() { optionsLoader.open(); }
                    }
                }
                ContentSection {
                    icon: "open_with"
                    title: Translation.tr("Placement")
                    ContentSubsection {
                        title: Translation.tr("Position")
                        description: Translation.tr("Drag between screens to move a widget. Drop outside all screens to remove it. Use the arrow keys to move it, or Shift and an arrow key for one-pixel steps.")
                        ConfigSelectionArray {
                            currentValue: root.selected?.placementStrategy ?? ""
                            options: [
                                {value: "free", displayName: Translation.tr("Free"), icon: "drag_pan"},
                                {value: "leastBusy", displayName: Translation.tr("Emptiest spot"), icon: "category"},
                                {value: "mostBusy", displayName: Translation.tr("Busiest spot"), icon: "shapes"}]
                            onSelected: value => DesktopWidgets.update(root.selectedUid, {placementStrategy: value})
                        }
                    }
                    ConfigComboRow {
                        visible: !root.sharedLayout && (root.selected?.screen === "*" || root.selected?.screen !== root.screenName)
                        icon: "monitor"
                        text: Translation.tr("Screen")
                        options: [{value: "*", displayName: Translation.tr("All screens")}].concat(root.screens.map(screen =>
                            ({value: screen.name, displayName: screen.name})))
                        currentValue: root.selected?.screen ?? ""
                        onSelected: value => {
                            if (!root.selected) return;
                            root.moveTo(value);
                        }
                    }
                    Repeater {
                        model: root.sharedLayout ? [] : root.screens.filter(screen => screen.name !== (root.selected?.screen === "*" ? root.screenName : root.selected?.screen))
                        delegate: ColumnLayout {
                            id: destination
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 1
                            ConfigNavRow {
                                objectName: "moveWidgetTo-" + destination.modelData.name
                                title: Translation.tr("Move to %1").arg(destination.modelData.label)
                                buttonIcon: "move_up"
                                trailingIcon: "arrow_outward"
                                onClicked: root.moveTo(destination.modelData.name)
                            }
                            ConfigNavRow {
                                objectName: "duplicateWidgetTo-" + destination.modelData.name
                                title: Translation.tr("Duplicate to %1").arg(destination.modelData.label)
                                buttonIcon: "content_copy"
                                trailingIcon: "arrow_outward"
                                onClicked: root.duplicate(destination.modelData.name)
                            }
                        }
                    }
                }
                ConfigNavRow {
                    title: Translation.tr("Delete widget")
                    buttonIcon: "remove_circle_outline"
                    trailingIcon: ""
                    onClicked: root.removeWidget(root.selectedUid, root.screenName)
                }
            }

            Flow {
                visible: root.disconnected.length > 0
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    height: 34
                    rightPadding: 4
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Disconnected screens")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
                Repeater {
                    model: root.disconnected
                    delegate: InstanceChip {
                        required property var modelData
                        record: modelData
                        StyledToolTip { text: modelData.screen }
                    }
                }
            }
        }
    }
    WidgetSearchTerms { id: searchTerms }
    Item {
        parent: root.contentItem
        height: 0
        width: 0
        opacity: 0
        Repeater {
            model: DesktopWidgets.catalog
            delegate: Item {
                id: searchGroup
                required property var modelData
                Repeater {
                    model: [searchGroup.modelData.name, Translation.tr("Style")].concat(searchTerms.byType[searchGroup.modelData.type] ?? [])
                    delegate: Item {
                        required property string modelData
                        height: 1
                        property bool settingsSearchable: true
                        property string searchWidgetType: searchGroup.modelData.type
                        property string title: modelData
                        property string description: searchGroup.modelData.name
                        property string searchText: searchGroup.modelData.name + " "
                            + (modelData === Translation.tr("Style") ? searchTerms.style : modelData)
                        property string icon: searchGroup.modelData.icon
                    }
                }
            }
        }
    }
}
