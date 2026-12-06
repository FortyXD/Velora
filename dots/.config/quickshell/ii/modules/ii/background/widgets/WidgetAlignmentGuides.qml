import QtQuick
import qs.modules.common

Item {
    id: root
    required property var alignment
    required property var area
    property real ratio: 1
    readonly property var barRect: alignment?.barRect
    enabled: false
    Rectangle {
        visible: root.alignment?.guideX != null
        x: (root.alignment?.guideX ?? 0) * root.ratio
        y: Math.min(root.area.y, root.barRect?.y ?? root.area.y) * root.ratio
        width: 1
        height: Math.max(root.area.y + root.area.height, (root.barRect?.y ?? 0) + (root.barRect?.height ?? 0)) * root.ratio - y
        color: Appearance.colors.colPrimary
    }
    Rectangle {
        visible: root.alignment?.guideY != null
        x: Math.min(root.area.x, root.barRect?.x ?? root.area.x) * root.ratio
        y: (root.alignment?.guideY ?? 0) * root.ratio
        width: Math.max(root.area.x + root.area.width, (root.barRect?.x ?? 0) + (root.barRect?.width ?? 0)) * root.ratio - x
        height: 1
        color: Appearance.colors.colPrimary
    }
    Rectangle {
        objectName: "alignedBarBlock"
        visible: !!root.barRect
        x: (root.barRect?.x ?? 0) * root.ratio
        y: (root.barRect?.y ?? 0) * root.ratio
        width: (root.barRect?.width ?? 0) * root.ratio
        height: (root.barRect?.height ?? 0) * root.ratio
        radius: Math.min(width, height) * 0.25
        color: "transparent"
        border.width: 1
        border.color: Appearance.colors.colPrimary
    }
}
