pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Dialogs
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

ContentSection {
    id: root
    required property string uid
    readonly property var record: DesktopWidgets.allItems.find(item => item.uid === uid)
    readonly property var saved: record?.options?.appearance
    readonly property string legacyCardStyle: Config.options.background.widgets.cardStyle
    readonly property string preset: DesktopWidgetStyle.preset(saved, legacyCardStyle)
    readonly property var look: DesktopWidgetStyle.resolve(saved, legacyCardStyle)
    readonly property color accent: DesktopWidgetStyle.accent(look.accent, Appearance.colors)
    readonly property color backgroundColor: DesktopWidgetStyle.background(look.background, Appearance.colors, accent)

    readonly property var backgrounds: [
        {value: "dock", displayName: Translation.tr("Same as dock"), icon: "dock_to_bottom"},
        {value: "tonal", displayName: Translation.tr("Tonal"), icon: "format_color_fill"},
        {value: "surface", displayName: Translation.tr("Surface"), icon: "layers"},
        {value: "transparent", displayName: Translation.tr("Transparent"), icon: "texture"}
    ]
    readonly property var accents: [
        {value: "primary", displayName: Translation.tr("Use theme color")},
        {value: "secondary", displayName: Translation.tr("Secondary color")},
        {value: "tertiary", displayName: Translation.tr("Tertiary color")}
    ]
    icon: "palette"
    title: Translation.tr("Widget appearance")

    function write(key, value) {
        if (record && preset === "custom") DesktopWidgets.setOption(uid, "appearance.custom." + key, value);
    }
    function pickColor(key, color) {
        dialog.ownerUid = uid;
        dialog.key = key;
        dialog.selectedColor = key === "background" ? color : Qt.rgba(color.r, color.g, color.b, 1);
        dialog.open();
    }

    component Field: ColumnLayout {
        id: field
        required property string label
        property alias currentValue: choices.currentValue
        property alias options: choices.options
        property bool colorField: false
        property color swatch: "transparent"
        property string swatchName: ""
        signal selected(var value)
        signal colorRequested()
        readonly property bool settingsSearchable: true
        readonly property string searchText: label
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 5
        StyledText {
            Layout.fillWidth: true
            text: field.label
            elide: Text.ElideRight
            color: Appearance.colors.colSubtext
            font.pixelSize: Appearance.font.pixelSize.small
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ChoiceDropdown {
                id: choices
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredWidth: 1
                Accessible.name: field.label + " · " + displayText
                onSelected: value => field.selected(value)
            }
            SettingsAction {
                visible: field.colorField
                objectName: field.swatchName
                implicitWidth: 40
                implicitHeight: 40
                buttonRadius: height / 2
                text: Translation.tr("Custom color")
                Accessible.name: field.label + " · " + text
                colBackground: Appearance.colors.colLayer3Base
                contentItem: Rectangle {
                    anchors.centerIn: parent
                    implicitWidth: 32
                    implicitHeight: 32
                    radius: width / 2
                    color: field.swatch
                    border.width: 1
                    border.color: Appearance.colors.colOutlineVariant
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "colorize"
                        iconSize: 16
                        color: Appearance.m3colors.contrastingInk(field.swatch.a > 0.5 ? field.swatch : Appearance.colors.colLayer3Base,
                            Appearance.colors.colOnLayer2)
                    }
                }
                StyledToolTip { text: Translation.tr("Custom color") }
                onClicked: field.colorRequested()
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        Layout.margins: 12
        columns: 2
        uniformCellWidths: true
        columnSpacing: 12
        Field {
            objectName: "widgetPresetChoice"
            label: Translation.tr("Style")
            currentValue: root.preset
            options: root.backgrounds.concat([
                {value: "outline", displayName: Translation.tr("Outlined"), icon: "border_style"},
                {value: "classic", displayName: Translation.tr("Classic"), icon: "widgets"},
                {value: "secondary", displayName: Translation.tr("Secondary color"), icon: "palette"},
                {value: "tertiary", displayName: Translation.tr("Tertiary color"), icon: "palette"},
                {value: "custom", displayName: Translation.tr("Custom style"), icon: "tune"}
            ])
            onSelected: value => {
                if (root.record && root.preset !== value) DesktopWidgets.setOption(root.uid, "appearance.preset", value);
            }
        }
        Field {
            objectName: "widgetSizeChoice"
            label: Translation.tr("Size")
            currentValue: root.record?.size ?? "medium"
            options: [{value: "small", displayName: Translation.tr("Small")},
                {value: "medium", displayName: Translation.tr("Medium")},
                {value: "large", displayName: Translation.tr("Large")}]
            onSelected: value => DesktopWidgets.update(root.uid, {size: value})
        }
    }
    GridLayout {
        visible: root.preset === "custom"
        Layout.fillWidth: true
        Layout.margins: 12
        columns: width >= 480 ? 2 : 1
        uniformCellWidths: true
        rowSpacing: 12
        columnSpacing: 12
        Field {
            objectName: "widgetBackgroundChoice"
            label: Translation.tr("Widget background")
            colorField: true
            swatch: root.backgroundColor
            swatchName: "widgetBackground-custom"
            currentValue: root.look.background
            options: root.backgrounds.concat(root.look.background.startsWith("#")
                ? [{value: root.look.background, displayName: root.look.background.toUpperCase()}] : [])
            onColorRequested: root.pickColor("background", swatch)
            onSelected: value => root.write("background", value)
        }
        Field {
            objectName: "widgetAccentChoice"
            label: Translation.tr("Accent color")
            colorField: true
            swatch: root.accent
            swatchName: "widgetAccent-custom"
            currentValue: root.look.accent
            options: root.accents.concat(root.look.accent.startsWith("#")
                ? [{value: root.look.accent, displayName: root.look.accent.toUpperCase()}] : [])
            onColorRequested: root.pickColor("accent", swatch)
            onSelected: value => root.write("accent", value)
        }
        Field {
            objectName: "widgetDesignChoice"
            label: Translation.tr("Widget design")
            currentValue: root.look.design
            options: [{value: "catalog", displayName: Translation.tr("Catalog style")},
                {value: "outline", displayName: Translation.tr("Outlined")},
                {value: "classic", displayName: Translation.tr("Classic")}]
            onSelected: value => root.write("design", value)
        }
        Field {
            objectName: "widgetCornerChoice"
            label: Translation.tr("Corners")
            currentValue: root.look.corners
            options: [{value: "auto", displayName: Translation.tr("Default")},
                {value: "square", displayName: Translation.tr("Square corners")},
                {value: "soft", displayName: Translation.tr("Soft corners")},
                {value: "round", displayName: Translation.tr("Round corners")}]
            onSelected: value => root.write("corners", value)
        }
    }
    onUidChanged: if (dialog?.visible) dialog.close()
    onPresetChanged: if (preset !== "custom" && dialog?.visible) dialog.close()
    ColorDialog {
        id: dialog
        property string ownerUid
        property string key
        objectName: "widgetColorDialog"
        title: Translation.tr("Custom color")
        options: key === "background" ? ColorDialog.ShowAlphaChannel : 0
        onAccepted: if (ownerUid === root.uid) root.write(key, selectedColor.toString())
    }
}
