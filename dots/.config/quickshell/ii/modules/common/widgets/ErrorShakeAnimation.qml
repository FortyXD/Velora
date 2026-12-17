pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common

/**
 * Wrong-password shake. Every duration goes through the shell's motion speed, so with
 * animations off the field simply stays where it is.
 */
SequentialAnimation {
    id: root

    required property Item target
    property real distance: 30

    NumberAnimation { target: root.target; property: "Layout.leftMargin"; to: -root.distance; duration: Appearance.scaledDuration(50) }
    NumberAnimation { target: root.target; property: "Layout.leftMargin"; to: root.distance; duration: Appearance.scaledDuration(50) }
    NumberAnimation { target: root.target; property: "Layout.leftMargin"; to: -root.distance / 2; duration: Appearance.scaledDuration(40) }
    NumberAnimation { target: root.target; property: "Layout.leftMargin"; to: root.distance / 2; duration: Appearance.scaledDuration(40) }
    NumberAnimation { target: root.target; property: "Layout.leftMargin"; to: 0; duration: Appearance.scaledDuration(30) }
}
