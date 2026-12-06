import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.settings

ContentSection {
    title: Translation.tr("Free windows")
    icon: "select_window"

    HyprSwitch {
        option: "shell:windows:free_remember_geometry"
        fallback: true
        buttonIcon: "restore"
        text: Translation.tr("Remember window sizes and positions")
    }
    HyprSwitch {
        option: "shell:windows:free_edge_snap"
        fallback: true
        buttonIcon: "view_quilt"
        text: Translation.tr("Drag to screen edges for snap layouts")
        description: Translation.tr("Use a side for half the screen, a corner for a quarter, or the top to maximize")
    }
    HyprSwitch {
        id: snapping
        option: "general:snap:enabled"
        fallback: true
        buttonIcon: "grid_guides"
        text: Translation.tr("Snap nearby edges together")
    }
    ContentSubsection {
        title: Translation.tr("Edge snapping")
        enabled: snapping.checked
        HyprSlider {
            option: "general:snap:window_gap"
            fallback: 4
            to: 100
            integer: true
            buttonIcon: "border_inner"
            text: Translation.tr("Snap distance between windows")
            valueText: Math.round(value) + " px"
        }
        HyprSlider {
            option: "general:snap:monitor_gap"
            fallback: 5
            to: 100
            integer: true
            buttonIcon: "border_outer"
            text: Translation.tr("Snap distance from screen edges")
            valueText: Math.round(value) + " px"
        }
        HyprSwitch {
            id: respectGaps
            option: "general:snap:respect_gaps"
            fallback: true
            buttonIcon: "space_bar"
            text: Translation.tr("Keep gaps when snapping edges")
        }
        HyprSlider {
            option: "general:gaps_in"
            enabled: HyprlandSettings.ready && respectGaps.checked
            fallback: 5
            to: 30
            integer: true
            buttonIcon: "border_inner"
            text: Translation.tr("Spacing between snapped windows")
            valueText: Math.round(value) + " px"
        }
        HyprSwitch {
            option: "general:snap:border_overlap"
            buttonIcon: "border_style"
            text: Translation.tr("Overlap borders when edges meet")
        }
    }
}
