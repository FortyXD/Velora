import QtCore
import QtQuick
import Quickshell
import qs.modules.common.functions

Image {
    id: root
    required property string icon
    property string desktopId: ""
    readonly property string fallback: Quickshell.iconPath("application-x-executable")
    readonly property string resolved: resolveIcon(icon)
    property string failedSource: ""

    function resolveIcon(name) {
        if (!name) return "";
        if (name.startsWith("/") || name.startsWith("file:")) return FileUtils.fileUrl(name);

        const base = name.replace(/\.(svgz?|png|xpm)$/i, "");
        const themed = Quickshell.iconPath(base, true);
        if (themed) return themed;
        // Qt can cache a theme miss for the lifetime of the shell. Applications also
        // install their original icons in hicolor or pixmaps in the XDG data directories.
        const location = StandardPaths.GenericDataLocation;
        const svg = StandardPaths.locate(location, "icons/hicolor/scalable/apps/" + base + ".svg").toString();
        if (svg) return svg;
        for (const size of [64, 128, 48, 96, 256, 512, 32, 24, 22, 16]) {
            const png = StandardPaths.locate(location, `icons/hicolor/${size}x${size}/apps/${base}.png`).toString();
            if (png) return png;
        }
        for (const extension of ["svg", "png", "xpm"]) {
            const pixmap = StandardPaths.locate(location, `pixmaps/${base}.${extension}`).toString();
            if (pixmap) return pixmap;
        }
        return "";
    }

    source: resolved && resolved !== failedSource ? resolved
        : (desktopId !== icon && resolveIcon(desktopId)) || fallback
    onStatusChanged: if (status === Image.Error && source.toString() === resolved) failedSource = resolved
    sourceSize: Qt.size(64 * Screen.devicePixelRatio, 64 * Screen.devicePixelRatio)
    fillMode: Image.PreserveAspectFit
    asynchronous: true
}
