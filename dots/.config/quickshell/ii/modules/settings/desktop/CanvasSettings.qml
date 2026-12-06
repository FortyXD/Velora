import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.modules.settings

ContentSection {
    title: Translation.tr("Infinite canvas")
    icon: "zoom_out_map"
    description: FreeWindows.nativeAvailable && !FreeWindows.canvasOptionsAvailable
        ? Translation.tr("Canvas navigation settings require the Velora Windows plugin built for your version of Hyprland.") : ""

    ContentSubsection {
        visible: FreeWindows.nativeChecked
        title: FreeWindows.nativeAvailable ? Translation.tr("Move around and zoom") : Translation.tr("Infinite canvas is unavailable")
        description: FreeWindows.canvasStatusHint
    }

    HyprSlider {
        option: "shell:windows:canvas_zoom_step"
        enabled: HyprlandSettings.ready && FreeWindows.canvasOptionsAvailable
        from: 1
        to: 100
        fallback: 16
        integer: true
        buttonIcon: "zoom_in"
        text: Translation.tr("Zoom per mouse wheel step")
        description: Translation.tr("Hold Super and scroll to zoom around the pointer")
        valueText: Math.round(value) + "%"
        defaultValueText: "16%"
    }
    HyprSwitch {
        option: "shell:windows:canvas_show_minimap"
        enabled: HyprlandSettings.ready && FreeWindows.canvasOptionsAvailable
        fallback: true
        buttonIcon: "map"
        text: Translation.tr("Show the minimap while navigating")
    }
    ShortcutRow { uid: "canvas.fit"; visible: bind !== null }
    ShortcutRow { uid: "canvas.reset"; visible: bind !== null }
}
