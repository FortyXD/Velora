pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

// Catalogue illustrations use fixed examples so opening the gallery never
// starts a clock, reads personal files or subscribes to desktop services.
Rectangle {
    id: root
    required property string kind
    required property string symbol
    implicitWidth: 200
    implicitHeight: 80
    radius: 10
    clip: true

    property color accent: Appearance.colors.colPrimary
    readonly property color ink: DesktopWidgetStyle.ink(accent, Appearance.colors.colOnSurface, color)
    readonly property color muted: ColorUtils.mix(ink, color, 0.61)
    readonly property color paper: DesktopWidgetStyle.paper(accent, color)
    color: Appearance.colors.colLayer0
    Accessible.ignored: true

    component Glyph: ScalableSymbol {
        color: root.ink; iconSize: 20
    }
    component Print: ScalableText {
        color: root.ink; font.pixelSize: 11; font.weight: Font.DemiBold
    }
    component Rule: Rectangle { radius: height / 2; height: 3; color: root.muted }

    Loader {
        id: drawing
        anchors.centerIn: parent
        width: 168; height: 68
        scale: Math.max(0, Math.min(1.13, (root.width - 12) / width, (root.height - 4) / height))
        sourceComponent: {
            switch (root.kind) {
            case 'fileShelf': return shelf;
            case 'folder': return directory;
            case 'tasks': return checklist;
            case 'favorites': return applications;
            case 'clock': return timepiece;
            case 'weather': return forecast;
            case 'systemMonitor': return readings;
            case 'media': return player;
            case 'audioSpectrum': return spectrum;
            case 'calendar': return month;
            case 'countdown': return days;
            case 'note': return memo;
            case 'pomodoro': return timer;
            default: return other;
            }
        }
    }

    Component {
        id: shelf
        Item {
            Row {
                anchors.centerIn: parent; spacing: 6
                Repeater {
                    model: [{icon:'folder', label:Translation.tr('Documents')}, {icon:'description', label:Translation.tr('Plan.pdf')}]
                    Rectangle {
                        required property var modelData
                        width: 74; height: 46; radius: 7; color: root.paper
                        Glyph { x: 7; y: 3; text: parent.modelData.icon; fill: 1; iconSize: 20 }
                        Glyph { anchors.right: parent.right; anchors.rightMargin: 5; y: 6; text: 'link'; iconSize: 12; color: root.muted }
                        Print { x: 7; y: 25; width: parent.width - 11; text: parent.modelData.label; elide: Text.ElideRight }
                    }
                }
            }
        }
    }
    Component {
        id: directory
        Item {
            Row {
                anchors.centerIn: parent; spacing: 7
                Repeater {
                    model: ['folder', 'folder', 'description']
                    Column {
                        required property string modelData
                        spacing: 2; width: 34
                        Glyph { anchors.horizontalCenter: parent.horizontalCenter; text: parent.modelData; fill: 1; iconSize: 31 }
                        Rule { anchors.horizontalCenter: parent.horizontalCenter; width: 20; height: 2 }
                    }
                }
            }
        }
    }
    Component {
        id: checklist
        Item {
            Column {
                anchors.centerIn: parent; spacing: 1
                Row {
                    spacing: 6
                    Glyph { text: 'check_box'; fill: 1; iconSize: 17 }
                    Print { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr('Plan the day'); font.strikeout: true; color: root.muted }
                }
                Row { spacing: 6; Glyph { text: 'check_box_outline_blank'; iconSize: 17 } Rule { anchors.verticalCenter: parent.verticalCenter; width: 70 } }
                Row { spacing: 6; Glyph { text: 'check_box_outline_blank'; iconSize: 17 } Rule { anchors.verticalCenter: parent.verticalCenter; width: 49 } }
            }
        }
    }
    Component {
        id: applications
        Item {
            Row {
                anchors.centerIn: parent; spacing: 6
                Repeater {
                    model: ['folder', 'language', 'terminal', 'draw']
                    Rectangle {
                        required property string modelData
                        width: 28; height: 28; radius: 8; color: root.paper
                        Glyph { anchors.centerIn: parent; text: parent.modelData; iconSize: 19 }
                    }
                }
            }
        }
    }
    Component {
        id: timepiece
        Item {
            Row {
                anchors.centerIn: parent; spacing: 10
                Glyph { anchors.verticalCenter: parent.verticalCenter; text: 'schedule'; iconSize: 31 }
                Print { text: '10:24'; font.pixelSize: 30; font.weight: Font.Medium; font.family: Appearance.font.family.numbers }
            }
        }
    }
    Component {
        id: forecast
        Item {
            Row {
                anchors.centerIn: parent; spacing: 9
                Glyph { anchors.verticalCenter: parent.verticalCenter; text: 'partly_cloudy_day'; iconSize: 40; fill: 1 }
                Print { text: '18°'; font.pixelSize: 32; font.weight: Font.Medium }
            }
        }
    }
    Component {
        id: readings
        Item {
            Row {
                anchors.centerIn: parent; spacing: 9
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    Print { text: 'CPU'; font.pixelSize: 9; color: root.muted }
                    Print { text: '32%'; font.pixelSize: 17 }
                }
                Row {
                    height: 34; spacing: 2
                    Repeater {
                        model: DesktopWidgetStyle.sampleCpuHistory
                        Rectangle { required property real modelData; anchors.bottom: parent.bottom; width: 4; height: modelData * parent.height; radius: 2; color: root.ink }
                    }
                }
            }
        }
    }
    Component {
        id: spectrum
        Item {
            SpectrumPlot {
                anchors.fill: parent
                anchors.margins: 7
                bands: DesktopWidgetStyle.sampleSpectrum
                ink: root.ink
            }
        }
    }
    Component {
        id: player
        Item {
            Row {
                anchors.centerIn: parent; spacing: 10
                Rectangle {
                    width: 40; height: 40; radius: 7; color: root.paper
                    Glyph { anchors.centerIn: parent; text: 'album'; iconSize: 32; fill: 1 }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter; spacing: 4
                    Rule { width: 60 }
                    Row { spacing: 3; Glyph { text: 'skip_previous'; iconSize: 17 } Glyph { text: 'play_arrow'; fill: 1; iconSize: 17 } Glyph { text: 'skip_next'; iconSize: 17 } }
                }
            }
        }
    }
    Component {
        id: month
        Item {
            Grid {
                anchors.centerIn: parent; columns: 7; spacing: 2
                Repeater {
                    model: 21
                    Rectangle {
                        required property int index
                        width: 16; height: 16; radius: 8; color: index === 11 ? root.ink : 'transparent'
                        Print { anchors.centerIn: parent; text: parent.index + 1; color: parent.index === 11 ? root.color : root.ink; font.pixelSize: 10 }
                    }
                }
            }
        }
    }
    Component {
        id: days
        Item {
            Row {
                anchors.centerIn: parent; spacing: 7
                Print { text: '24'; font.pixelSize: 33; font.weight: Font.Medium }
                Print { anchors.baseline: parent.children[0].baseline; text: Translation.tr('days left') }
            }
        }
    }
    Component {
        id: memo
        Item {
            Rectangle {
                anchors.centerIn: parent; width: 102; height: 48; radius: 5; color: root.paper
                Rectangle { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; height: 32; width: 3; radius: 1; color: root.ink }
                Column {
                    anchors.centerIn: parent; spacing: 4
                    Print { width: 82; text: Translation.tr('Plan the day'); elide: Text.ElideRight; font.pixelSize: 10 }
                    Rule { width: 60 } Rule { width: 43 }
                }
            }
        }
    }
    Component {
        id: timer
        Item {
            Column {
                anchors.centerIn: parent; spacing: 4
                Row {
                    id: readout
                    spacing: 8
                    Print { text: '25:00'; font.pixelSize: 24; font.weight: Font.Medium; font.family: Appearance.font.family.numbers }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter; width: 22; height: 22; radius: 11; color: root.paper
                        Glyph { anchors.centerIn: parent; text: 'play_arrow'; iconSize: 16; fill: 1 }
                    }
                }
                Rectangle {
                    width: readout.width; height: 3; radius: 2; color: root.paper
                    Rule { width: parent.width * 0.66; height: parent.height; color: root.ink }
                }
            }
        }
    }
    Component { id: other; Item { Glyph { anchors.centerIn: parent; text: root.symbol; iconSize: 30 } } }
}
