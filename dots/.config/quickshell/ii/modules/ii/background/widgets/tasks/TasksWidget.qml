pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import QtQuick.Layouts
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

DesktopWidgetCard {
    id: root
    configEntryName: "tasks"
    property bool editing: false
    readonly property var tasks: preview ? [{content: Translation.tr("Plan the day"), done: true},
        {content: Translation.tr("Check for updates"), done: false}]
        : widgetActive ? Todo.list : []
    function finish() {
        const content = input.text.trim();
        if (content && !preview) Todo.addTask(content);
        editing = false;
        input.text = "";
    }
    onEditingChanged: {
        if (preview) return;
        GlobalStates.desktopWidgetEditing = editing;
        if (editing) Qt.callLater(() => input.forceActiveFocus());
    }
    onWidgetActiveChanged: if (!widgetActive) editing = false
    Component.onDestruction: if (editing) GlobalStates.desktopWidgetEditing = false

    ColumnLayout {
        anchors.fill: parent
        spacing: root.px(5)
        RowLayout {
            Layout.fillWidth: true
            WidgetCardTitle { card: root; text: Translation.tr("Tasks") }
            WidgetCardAction {
                card: root; buttonIcon: root.editing ? "check" : "add"; label: Translation.tr("Add task")
                enabled: !root.preview
                onClicked: root.editing ? root.finish() : root.editing = true
            }
        }
        ToolbarTextField {
            id: input
            renderType: TextInput.CurveRendering
            Layout.fillWidth: true
            Layout.fillHeight: false
            visible: root.editing
            placeholderText: Translation.tr("New task")
            onAccepted: root.finish()
            Keys.onEscapePressed: { root.editing = false; input.text = ""; }
        }
        ListView {
            id: list
            objectName: "taskList"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 0
            clip: true
            model: root.tasks
            boundsBehavior: Flickable.StopAtBounds
            QQC.ScrollBar.vertical: QQC.ScrollBar {}
            delegate: RippleButton {
                id: task
                required property int index
                required property var modelData
                width: list.width
                implicitHeight: root.px(34)
                leftPadding: root.px(root.illustrated ? 3 : 5)
                rightPadding: root.px(5)
                enabled: !root.preview
                opacity: 1
                Accessible.name: modelData.content
                Accessible.role: Accessible.CheckBox
                Accessible.checkable: true
                Accessible.checked: modelData.done
                colBackgroundHover: root.colLayer
                onClicked: modelData.done ? Todo.markUnfinished(index) : Todo.markDone(index)
                contentItem: RowLayout {
                    spacing: root.px(root.illustrated ? 9 : 5)
                    ScalableSymbol {
                        text: task.modelData.done ? "check_box" : "check_box_outline_blank"
                        fill: root.illustrated && task.modelData.done ? 1 : 0
                        iconSize: root.px(root.illustrated ? 25 : 20)
                        color: root.illustrated ? root.illustrationInk : root.colAccent
                    }
                    ScalableText {
                        Layout.fillWidth: true
                        text: task.modelData.content
                        font.pixelSize: root.px(Appearance.font.pixelSize.small)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.strikeout: task.modelData.done
                        font.weight: root.illustrated ? Font.DemiBold : Font.Normal
                        color: !root.illustrated ? (task.modelData.done ? root.colOnCardVariant : root.colOnCard)
                            : task.modelData.done ? ColorUtils.mix(root.illustrationInk, root.illustrationBackground, 0.68) : root.illustrationInk
                    }
                }
            }
            WidgetCardPlaceholder {
                card: root
                visible: list.count === 0
                symbol: "checklist"
                text: Translation.tr("No tasks yet")
            }
        }
    }
}
