import QtQuick
import qs.modules.common
import "../../common/widgets/shapes/material-shapes.js" as MaterialShapes
import "../../common/widgets/shapes/shapes/morph.js" as Morph

Canvas {
    id: root
    required property var polygon
    required property color color
    property bool selected: false
    // Keep one correspondence so reversing selection continues from the visible contour.
    readonly property var morph: new Morph.Morph(MaterialShapes.getCircle(), root.polygon)
    readonly property int duration: Appearance.scaledDuration(350)
    property real progress: selected ? 1 : 0

    onDurationChanged: if (duration === 0) progressAnimation.complete()
    Behavior on progress {
        NumberAnimation {
            id: progressAnimation
            duration: root.duration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
        }
    }

    onProgressChanged: requestPaint()
    onColorChanged: requestPaint()
    onMorphChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        const cubics = root.morph.asCubics(root.progress);
        if (!cubics.length) return;
        ctx.save();
        ctx.scale(width, height);
        ctx.fillStyle = root.color;
        ctx.beginPath();
        ctx.moveTo(cubics[0].anchor0X, cubics[0].anchor0Y);
        for (const cubic of cubics)
            ctx.bezierCurveTo(cubic.control0X, cubic.control0Y, cubic.control1X, cubic.control1Y, cubic.anchor1X, cubic.anchor1Y);
        ctx.closePath();
        ctx.fill();
        ctx.restore();
    }
}
