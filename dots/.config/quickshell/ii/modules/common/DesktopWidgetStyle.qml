pragma Singleton
import QtQuick
import qs.modules.common.functions

QtObject {
    readonly property var sampleCpuHistory: [0.22, 0.34, 0.28, 0.50, 0.68, 0.62, 0.41, 0.50, 0.74, 0.90, 0.63, 0.46, 0.55, 0.32]
    readonly property var sampleSpectrum: [70, 260, 730, 960, 650, 310, 460, 700, 500, 300, 240, 430, 640, 430, 240, 140, 320, 470, 240, 130, 180, 90, 55, 28]
    readonly property var presets: ["dock", "tonal", "surface", "transparent", "outline", "classic", "secondary", "tertiary", "custom"]

    // Older layouts stored the design, colors and corners directly on appearance.
    // Keep that combination editable when opening a previously configured widget.
    function legacy(style, cardStyle) {
        const design = style?.design ?? "classic";
        const background = design === "classic" && ["surface", "transparent"].includes(cardStyle) ? cardStyle : "dock";
        return {design, background: style?.background || background,
            accent: style?.accent && style.accent !== "auto" ? style.accent : "primary",
            corners: style?.corners ?? (design === "classic" ? "auto" : "soft")};
    }
    function preset(style, cardStyle) {
        if (presets.includes(style?.preset)) return style.preset;
        const look = legacy(style, cardStyle);
        const usualCorners = look.design === "classic" ? "auto" : "soft";
        if (style?.custom || look.background !== "dock" || look.accent !== "primary" || look.corners !== usualCorners)
            return "custom";
        return look.design === "catalog" ? "dock" : look.design;
    }
    function resolve(style, cardStyle) {
        if (!presets.includes(style?.preset) || style.preset === "custom")
            return Object.assign(legacy(style, cardStyle), style?.custom ?? {});
        const value = style.preset;
        const design = value === "classic" || value === "outline" ? value : "catalog";
        return {design, background: ["tonal", "surface", "transparent"].includes(value) ? value : "dock",
            accent: value === "secondary" || value === "tertiary" ? value : "primary",
            corners: design === "classic" ? "auto" : "soft"};
    }
    function accent(choice, palette) {
        if (/^#[0-9a-f]{6}$/i.test(choice)) return choice;
        switch (choice) {
        case 'secondary': return palette.colSecondary ?? palette.colPrimary;
        case 'tertiary': return palette.colTertiary ?? palette.colPrimary;
        default: return palette.colPrimary;
        }
    }
    function background(choice, palette, accentColor = palette.colPrimary) {
        switch (choice) {
        case "tonal": return ColorUtils.mix(accentColor, palette.colLayer0, 0.18);
        case "surface": return ColorUtils.transparentize(palette.colLayer2Base, 0.08);
        case "transparent": return "transparent";
        default: return /^#(?:[0-9a-f]{6}|[0-9a-f]{8})$/i.test(choice) ? choice : palette.colLayer0;
        }
    }
    function ink(accent, onSurface, surface) {
        return Appearance.m3colors.contrastingInk(surface, ColorUtils.mix(accent, onSurface, 0.43));
    }
    function paper(accent, base) { return ColorUtils.mix(accent, base, ColorUtils.isDark(base) ? 0.32 : 0.21); }
    function radius(corners, design) {
        return corners === "auto" && design === "classic" ? Appearance.rounding.verylarge
            : corners === "square" ? 3 : corners === "round" ? 30 : 15;
    }
}
