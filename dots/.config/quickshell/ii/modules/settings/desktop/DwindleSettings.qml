import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.settings

ContentSection {
    title: Translation.tr("Dwindle")
    icon: "view_quilt"

    HyprSlider {
        option: "dwindle:default_split_ratio"
        fallback: 1
        from: 0.1
        to: 1.9
        buttonIcon: "vertical_split"
        text: Translation.tr("Default split share")
        valueText: Math.round(value * 50) + "%"
        defaultValueText: "50%"
    }
    HyprChoice {
        option: "dwindle:split_bias"
        fallback: 0
        title: Translation.tr("Apply split share to")
        choices: [
            { displayName: Translation.tr("Left or top window"), value: 0 },
            { displayName: Translation.tr("Existing window"), value: 1 }
        ]
    }
    HyprChoice {
        option: "dwindle:force_split"
        fallback: 0
        title: Translation.tr("Place new windows")
        choices: [
            { displayName: Translation.tr("Near the pointer"), value: 0 },
            { displayName: Translation.tr("Left or top"), value: 1 },
            { displayName: Translation.tr("Right or bottom"), value: 2 }
        ]
    }
    HyprSwitch {
        option: "dwindle:use_active_for_splits"
        fallback: true
        buttonIcon: "select_window"
        text: Translation.tr("Split the focused window")
        description: Translation.tr("When off, split the window under the pointer")
    }
    HyprSwitch {
        id: smartSplit
        option: "dwindle:smart_split"
        buttonIcon: "ads_click"
        text: Translation.tr("Choose split direction with the pointer")
        description: Translation.tr("Place the pointer near the edge where the new window should open")
    }
    HyprSwitch {
        option: "dwindle:preserve_split"
        fallback: true
        enabled: HyprlandSettings.ready && !smartSplit.checked
        checked: smartSplit.checked || HyprlandSettings.get(option, fallback)
        buttonIcon: "splitscreen_vertical_add"
        text: Translation.tr("Keep split direction")
        description: Translation.tr("A split stays horizontal or vertical when windows are resized")
    }
    HyprSwitch {
        option: "dwindle:permanent_direction_override"
        buttonIcon: "repeat"
        text: Translation.tr("Reuse the preselected split direction")
    }
    HyprSlider {
        option: "dwindle:split_width_multiplier"
        fallback: 1
        from: 0.1
        to: 3
        buttonIcon: "aspect_ratio"
        text: Translation.tr("Width multiplier for automatic splits")
    }
    HyprSwitch {
        option: "dwindle:smart_resizing"
        buttonIcon: "open_in_full"
        text: Translation.tr("Resize from the nearest corner")
    }
    HyprSwitch {
        option: "dwindle:precise_mouse_move"
        buttonIcon: "drag_pan"
        text: Translation.tr("Place dragged windows at the pointer")
    }
    HyprSlider {
        option: "dwindle:special_scale_factor"
        fallback: 1
        buttonIcon: "picture_in_picture"
        text: Translation.tr("Window size on special workspaces")
        valueText: Math.round(value * 100) + "%"
        defaultValueText: "100%"
    }
}
