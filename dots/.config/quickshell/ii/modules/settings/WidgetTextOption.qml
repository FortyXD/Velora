import QtQuick
import qs.modules.common.widgets

// Preserve the draft while the shell acknowledges earlier settings changes.
// Each editor belongs to one widget, including while its form is being closed.
ConfigTextRow {
    id: root
    required property string savedValue
    property bool dirty: false
    signal committed(string newValue)

    function finish() {
        if (!dirty) return;
        dirty = false;
        if (value !== savedValue) committed(value);
    }
    Component.onCompleted: value = savedValue
    onSavedValueChanged: if (!dirty) value = savedValue
    onValueChanged: if (textField.activeFocus && value !== savedValue) dirty = true
    onEditingFinished: finish()
    Component.onDestruction: finish()
}
