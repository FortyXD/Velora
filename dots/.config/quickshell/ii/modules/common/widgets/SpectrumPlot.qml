import QtQuick
import qs.modules.common.functions

Canvas {
    id: root
    required property var bands
    required property color ink
    property real lineWidth: 2
    antialiasing: true
    onBandsChanged: requestPaint()
    onInkChanged: requestPaint()
    onLineWidthChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        const inset = lineWidth / 2;
        const baseline = height - inset;
        const span = width - lineWidth;
        if (span <= 0 || height <= lineWidth) return;

        ctx.lineWidth = 1;
        ctx.strokeStyle = ColorUtils.transparentize(ink, 0.89);
        ctx.beginPath();
        for (const fraction of [1 / 3, 2 / 3]) {
            const y = Math.round(baseline * fraction) + 0.5;
            ctx.moveTo(inset, y);
            ctx.lineTo(width - inset, y);
        }
        ctx.stroke();

        const n = bands.length;
        const dx = span / Math.max(1, n - 1);
        const yFor = i => baseline - (baseline - inset) * bands[i] / 1000;
        ctx.beginPath();
        ctx.moveTo(inset, n > 1 ? yFor(0) : baseline);
        for (let i = 1; i < n - 1; ++i) {
            const x = inset + i * dx;
            const y = yFor(i);
            ctx.quadraticCurveTo(x, y, x + dx / 2, (y + yFor(i + 1)) / 2);
        }
        ctx.lineTo(width - inset, n > 1 ? yFor(n - 1) : baseline);
        ctx.lineWidth = lineWidth;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.strokeStyle = ink;
        ctx.stroke();

        if (n < 2) return;
        ctx.lineTo(width - inset, height);
        ctx.lineTo(inset, height);
        ctx.closePath();
        const fill = ctx.createLinearGradient(0, 0, 0, height);
        fill.addColorStop(0, ColorUtils.transparentize(ink, 0.48));
        fill.addColorStop(1, ColorUtils.transparentize(ink, 0.95));
        ctx.fillStyle = fill;
        ctx.fill();
    }
}
