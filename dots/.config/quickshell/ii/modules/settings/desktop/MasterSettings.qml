import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.settings

ContentSection {
    id: root
    title: Translation.tr("Master")
    icon: "view_sidebar"

    readonly property var sides: [
        { displayName: Translation.tr("Left"), value: "left" },
        { displayName: Translation.tr("Right"), value: "right" },
        { displayName: Translation.tr("Top"), value: "top" },
        { displayName: Translation.tr("Bottom"), value: "bottom" }
    ]

    HyprChoice {
        option: "master:orientation"
        fallback: "left"
        title: Translation.tr("Master area position")
        choices: root.sides.concat([{ displayName: Translation.tr("Center"), value: "center" }])
    }
    HyprSlider {
        option: "master:mfact"
        fallback: 0.55
        buttonIcon: "vertical_split"
        text: Translation.tr("Master area size")
        valueText: Math.round(value * 100) + "%"
        defaultValueText: "55%"
    }
    HyprChoice {
        option: "master:new_status"
        fallback: "slave"
        title: Translation.tr("New windows join")
        choices: [
            { displayName: Translation.tr("Stack"), value: "slave" },
            { displayName: Translation.tr("Master area"), value: "master" },
            { displayName: Translation.tr("Same area as focused window"), value: "inherit" }
        ]
    }
    HyprChoice {
        option: "master:new_on_active"
        fallback: "none"
        title: Translation.tr("Insert new windows")
        choices: [
            { displayName: Translation.tr("In stack order"), value: "none" },
            { displayName: Translation.tr("Before the focused window"), value: "before" },
            { displayName: Translation.tr("After the focused window"), value: "after" }
        ]
    }
    HyprSwitch {
        option: "master:new_on_top"
        buttonIcon: "vertical_align_top"
        text: Translation.tr("Add windows to the top of the stack")
    }
    HyprSwitch {
        option: "master:always_keep_position"
        buttonIcon: "push_pin"
        text: Translation.tr("Keep a lone master window in place")
    }
    HyprSwitch {
        option: "master:allow_small_split"
        buttonIcon: "splitscreen"
        text: Translation.tr("Allow extra master windows in a horizontal split")
    }
    HyprSwitch {
        option: "master:focus_master_on_close"
        buttonIcon: "ads_click"
        text: Translation.tr("Focus the master window after closing a window")
    }
    HyprSwitch {
        option: "master:drop_at_cursor"
        fallback: true
        buttonIcon: "drag_pan"
        text: Translation.tr("Place dragged windows at the pointer")
    }
    HyprSwitch {
        option: "master:smart_resizing"
        fallback: true
        buttonIcon: "open_in_full"
        text: Translation.tr("Resize from the nearest corner")
    }
    HyprSlider {
        option: "master:special_scale_factor"
        fallback: 1
        buttonIcon: "picture_in_picture"
        text: Translation.tr("Window size on special workspaces")
        valueText: Math.round(value * 100) + "%"
        defaultValueText: "100%"
    }
    ContentSubsection {
        title: Translation.tr("Centered master area")
        enabled: HyprlandSettings.get("master:orientation", "left") === "center"
        HyprSlider {
            option: "master:slave_count_for_center_master"
            fallback: 2
            from: 0
            to: 10
            integer: true
            buttonIcon: "view_column"
            text: Translation.tr("Stack windows needed to center the master")
        }
        HyprChoice {
            option: "master:center_master_fallback"
            fallback: "left"
            title: Translation.tr("Position below that count")
            choices: root.sides
        }
        HyprSwitch {
            option: "master:center_ignores_reserved"
            buttonIcon: "fullscreen"
            text: Translation.tr("Center across the full screen, including panel space")
        }
    }
}
