pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services

ColumnLayout {
    id: root
    required property var rows
    property int limit: rows.length
    spacing: 2

    component Cell: Text {
        color: Appearance.colors.colOnLayer1
        font.family: Appearance.font.family.monospace
        font.pixelSize: Appearance.font.pixelSize.smaller
        textFormat: Text.PlainText
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignRight
    }
    component ProcessRow: RowLayout {
        id: entry
        property var row: null
        Layout.fillWidth: true
        spacing: 6
        Cell {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignLeft
            text: entry.row?.name ?? Translation.tr("Process")
        }
        Cell { Layout.preferredWidth: implicitFontWidth.advanceWidth * 7; text: entry.row?.pid ?? "PID" }
        Cell { Layout.preferredWidth: implicitFontWidth.advanceWidth * 6; text: entry.row ? (entry.row.cpu?.toFixed(1) ?? "—") : Translation.tr("CPU %") }
        Cell {
            Layout.preferredWidth: implicitFontWidth.advanceWidth * 9
            text: entry.row ? (entry.row.rss_kib == null ? "—" : (entry.row.rss_kib / 1024).toFixed(1)) : Translation.tr("RSS (MiB)")
        }
    }
    TextMetrics { id: implicitFontWidth; font.family: Appearance.font.family.monospace; font.pixelSize: Appearance.font.pixelSize.smaller; text: "0" }
    ProcessRow {}
    Repeater {
        model: Math.min(root.limit, root.rows.length)
        ProcessRow { required property int index; row: root.rows[index] }
    }
}
