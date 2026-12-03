import QtQuick
import qs.modules.common.widgets

// Only lock, dark_mode, logout, restart_alt and power_settings_new, at menu size.
// Resolve variable shaping and degenerate contours offline,
// rather than asking Qt's GPU glyph renderers to interpret them on every fill step.
MaterialSymbol {
    id: root
    FontLoader {
        id: symbols
        source: "../../../assets/fonts/velora-session-symbols.ttf"
    }
    renderType: Text.QtRendering
    font {
        family: symbols.name
        styleName: ""
        weight: Font.Normal
        variableAxes: ({})
        features: ({ "salt": Math.round(root.truncatedFill * 10) })
    }
}
