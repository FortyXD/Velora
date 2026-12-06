.pragma library

var gridStep = 8;

function factor(size) {
    if (size === "small" || size === "S") return 0.8;
    if (size === "large" || size === "L") return 1.25;
    return 1;
}

function workArea(width, height, reserved) {
    const [left, top, right, bottom] = reserved || [0, 0, 0, 0];
    return { x: left, y: top, width: Math.max(0, width - left - right), height: Math.max(0, height - top - bottom) };
}

function clamp(value, start, length, extent) {
    return Math.max(start, Math.min(Math.round(value), start + length - extent));
}

function contains(rect, x, y) {
    return x >= rect.x && x < rect.x + rect.width && y >= rect.y && y < rect.y + rect.height;
}

function snapAxis(value, size, start, length, peers, axis, extent, tolerance, barRects) {
    const last = Math.max(start, start + length - size);
    const raw = clamp(value, start, length, size);
    let position = clamp(start + Math.round((raw - start) / gridStep) * gridStep, start, length, size);
    let guide = null;
    let barRect = null;
    let nearest = tolerance + 1;
    function consider(origin, line, source) {
        origin = Math.round(origin);
        const distance = Math.abs(raw - origin);
        if (origin < start || origin > last || distance >= nearest || distance > tolerance) return;
        nearest = distance;
        position = origin;
        guide = line;
        barRect = source ?? null;
    }
    function alignRect(rect, source) {
        const leading = rect[axis], trailing = leading + rect[extent];
        consider(leading, leading, source);
        consider(trailing - size, trailing, source);
        consider(trailing, trailing, source);
        consider(leading - size, leading, source);
        const middle = (leading + trailing) / 2;
        consider(middle - size / 2, middle, source);
    }
    for (const rect of barRects) alignRect(rect, rect);
    consider(start, start);
    consider(last, start + length);
    for (const rect of peers) alignRect(rect, null);
    return {position, guide, barRect};
}

function snapRect(x, y, size, area, rectangles, uid, tolerance = 6, bar = null) {
    const peers = rectangles.filter(rect => rect.uid !== uid);
    const horizontal = snapAxis(x, size.width, area.x, area.width, peers, "x", "width", tolerance, !bar?.vertical ? bar?.rects ?? [] : []);
    const vertical = snapAxis(y, size.height, area.y, area.height, peers, "y", "height", tolerance, bar?.vertical ? bar.rects : []);
    return {x: horizontal.position, y: vertical.position, guideX: horizontal.guide, guideY: vertical.guide,
        barRect: horizontal.barRect ?? vertical.barRect};
}
