pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ColumnLayout {
    id: root
    property alias query: search.text
    required property Item dragSurface
    signal addRequested(string type)
    readonly property string title: Translation.tr("Widget catalog")
    readonly property bool settingsSearchable: true
    readonly property bool settingsSection: true
    readonly property string searchText: title
    readonly property int columns: cards.columns
    Layout.fillWidth: true
    spacing: 12

    function tileFor(type) {
        for (let i = 0; i < tiles.count; ++i) {
            const tile = tiles.itemAt(i);
            if (tile?.modelData.type === type) return tile;
        }
        return null;
    }
    GridLayout {
        Layout.fillWidth: true
        columns: width < 410 ? 1 : 2
        columnSpacing: 12
        rowSpacing: 8
        StyledText {
            Layout.fillWidth: true
            text: root.title
            color: Appearance.colors.colOnLayer1
            font.pixelSize: Appearance.font.pixelSize.large
            font.weight: Font.DemiBold
        }
        Item {
            Layout.fillWidth: parent.columns === 1
            Layout.preferredWidth: parent.columns === 1 ? -1 : Math.min(290, parent.width * 0.43)
            implicitHeight: 40
            ToolbarTextField {
                id: search
                objectName: "desktopCatalogSearch"
                anchors.fill: parent
                leftPadding: 38
                rightPadding: clearButton.visible ? 36 : 12
                placeholderText: Translation.tr("Search widgets")
                Accessible.name: placeholderText
                background: Rectangle {
                    radius: Appearance.rounding.small
                    color: Appearance.colors.colLayer2
                    border.width: search.activeFocus ? 2 : 1
                    border.color: search.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant
                }
            }
            MaterialSymbol {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                text: "search"
                color: Appearance.colors.colSubtext
                iconSize: 18
            }
            SettingsAction {
                id: clearButton
                visible: search.text.length > 0
                anchors.right: parent.right
                anchors.rightMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 32
                implicitHeight: 32
                buttonRadius: Appearance.rounding.full
                text: Translation.tr("Clear")
                contentItem: MaterialSymbol { text: "close"; iconSize: 16; horizontalAlignment: Text.AlignHCenter }
                onClicked: { search.clear(); search.forceActiveFocus(); }
            }
        }
    }

    GridLayout {
        id: cards
        objectName: "desktopCatalogCards"
        Layout.fillWidth: true
        columns: width >= 900 ? 4 : width >= 650 ? 3 : width >= 415 ? 2 : 1
        uniformCellWidths: true
        columnSpacing: 12
        rowSpacing: 12
        Repeater {
            id: tiles
            model: {
                if (!root.visible) return [];
                const query = search.text.trim().toLocaleLowerCase();
                const entries = DesktopWidgets.catalog.filter(entry =>
                    (entry.name + " " + entry.description).toLocaleLowerCase().includes(query));
                // File collections and folders are the desktop's entry points to documents.
                const order = ["fileShelf", "folder", "clock", "tasks", "note", "calendar",
                    "favorites", "weather", "media", "audioSpectrum", "pomodoro", "countdown", "systemMonitor"];
                return entries.sort((a, b) => order.indexOf(a.type) - order.indexOf(b.type));
            }
            delegate: Rectangle {
                id: tile
                required property var modelData
                objectName: "desktopCatalog-" + modelData.type
                Layout.fillWidth: true
                Layout.fillHeight: true
                implicitWidth: 170
                implicitHeight: body.implicitHeight + 18
                radius: Appearance.rounding.normal
                color: pointer.containsMouse ? Appearance.colors.colLayer2Hover : Appearance.colors.colLayer2
                border.width: 1
                border.color: addButton.activeFocus ? Appearance.colors.colPrimary : Appearance.colors.colOutlineVariant

                MouseArea {
                    id: pointer
                    anchors.fill: parent
                    hoverEnabled: true
                    preventStealing: true
                    cursorShape: ghost.Drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property point origin
                    onPressed: event => {
                        addButton.forceActiveFocus(Qt.MouseFocusReason);
                        origin = tile.mapToItem(root.dragSurface, event.x, event.y);
                    }
                    onPositionChanged: event => {
                        if (!pressed) return;
                        const p = tile.mapToItem(root.dragSurface, event.x, event.y);
                        if (!ghost.Drag.active && Math.hypot(p.x - origin.x, p.y - origin.y) < Qt.styleHints.startDragDistance) return;
                        ghost.x = p.x - ghost.width / 2;
                        ghost.y = p.y - ghost.height / 2;
                        ghost.Drag.active = true;
                    }
                    onReleased: {
                        if (ghost.Drag.active) ghost.Drag.drop();
                        else root.addRequested(tile.modelData.type);
                    }
                    onCanceled: ghost.Drag.cancel()
                }
                ColumnLayout {
                    id: body
                    anchors.fill: parent
                    anchors.margins: 9
                    spacing: 8
                    WidgetSample {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 80
                        kind: tile.modelData.type
                        symbol: tile.modelData.icon
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 3
                        Layout.rightMargin: 2
                        spacing: 5
                        StyledText {
                            Layout.fillWidth: true
                            text: tile.modelData.name
                            font.pixelSize: Appearance.font.pixelSize.normal
                            font.weight: Font.DemiBold
                            color: Appearance.colors.colOnLayer2
                            wrapMode: Text.Wrap
                        }
                        SettingsAction {
                            id: addButton
                            objectName: "addDesktopWidget-" + tile.modelData.type
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            buttonRadius: Appearance.rounding.full
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            text: Translation.tr("Add %1").arg(tile.modelData.name)
                            Accessible.description: tile.modelData.description
                            contentItem: MaterialSymbol {
                                text: "add"; iconSize: 19; color: Appearance.colors.colOnSecondaryContainer
                                horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                            }
                            onClicked: root.addRequested(tile.modelData.type)
                            StyledToolTip { text: addButton.text }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 3
                        Layout.rightMargin: 3
                        Layout.bottomMargin: 3
                        text: tile.modelData.description
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer2
                        opacity: 0.82
                        wrapMode: Text.Wrap
                        verticalAlignment: Text.AlignTop
                    }
                }
                Rectangle {
                    id: ghost
                    parent: root.dragSurface
                    property string widgetType: tile.modelData.type
                    width: 40; height: 40; radius: 12
                    z: 50
                    color: Appearance.colors.colPrimaryContainer
                    visible: Drag.active
                    Drag.source: ghost
                    Drag.keys: ["velora-widget-catalog"]
                    Drag.hotSpot: Qt.point(width / 2, height / 2)
                    MaterialSymbol { anchors.centerIn: parent; text: tile.modelData.icon; color: Appearance.colors.colOnPrimaryContainer }
                }
            }
        }
    }
    StyledText {
        visible: tiles.count === 0
        Layout.fillWidth: true
        Layout.topMargin: 12
        text: Translation.tr("No matching widgets")
        color: Appearance.colors.colSubtext
    }
}
