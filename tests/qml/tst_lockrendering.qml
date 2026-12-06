import QtQuick
import QtTest
import "theme"
import "shapes/material-shapes.js" as Shapes

Item {
    id: scene
    width: 800; height: 600
    Component { id: action; SessionActionButton { width: implicitWidth; height: implicitHeight; buttonIcon: "lock"; buttonText: "Блокировка" } }
    Component { id: clock; LockClock { width: implicitWidth; height: implicitHeight; scale: 1.15 } }
    Component { id: spy; SignalSpy {} }

    TestCase {
        name: "LockRendering"
        when: windowShown

        function find(item, predicate) {
            if (predicate(item)) return item;
            for (const child of item.children) {
                const result = find(child, predicate);
                if (result) return result;
            }
            return null;
        }
        function init() { Appearance.animationSpeed = 1; }
        function cleanup() { Appearance.animationSpeed = 1; }
        function shapeOf(button) { return find(button, item => item.morph !== undefined); }

        function test_clock_renderers_data() {
            return [1, 1.15, 1.3, 2].map(value => ({tag: String(value), scale: value}));
        }
        function test_clock_renderers(data) {
            const item = createTemporaryObject(clock, scene, {scale: data.scale});
            for (const text of ["12:48", "Заблокировано", "lock"]) {
                const glyph = find(item, child => child.text === text);
                verify(glyph !== null, text);
                compare(glyph.renderType, Text.QtRendering);
            }
        }

        function test_reversal_data() {
            return [
                {tag: "lock", polygon: Shapes.getCookie9Sided()},
                {tag: "sleep", polygon: Shapes.getClover4Leaf()},
                {tag: "logout", polygon: Shapes.getPentagon()},
                {tag: "reboot", polygon: Shapes.getCookie12Sided()},
                {tag: "shutdown", polygon: Shapes.getSoftBurst()}
            ];
        }
        function test_reversal(data) {
            const button = createTemporaryObject(action, scene, {selectedShape: data.polygon});
            const shape = shapeOf(button);
            verify(shape !== null);
            const morph = shape.morph;
            button.selected = true;
            tryVerify(() => shape.progress > 0.05 && shape.progress < 0.95);
            const progress = shape.progress;
            const points = shape.morph.asCubics(progress)[0].points;
            button.selected = false;
            compare(shape.morph, morph);
            fuzzyCompare(shape.progress, progress, 0.00001);
            compare(shape.morph.asCubics(shape.progress)[0].points, points);
            wait(40);
            const reversed = shape.progress;
            button.selected = true;
            fuzzyCompare(shape.progress, reversed, 0.00001);
            tryCompare(shape, "progress", 1);
            compare(shape.morph, morph);
        }

        function test_icon_fill_transition_is_preserved() {
            const button = createTemporaryObject(action, scene);
            const icon = find(button, child => child.text === "lock");
            Appearance.animationSpeed = 0.25;
            button.selected = true;
            tryVerify(() => icon.fill > 0 && icon.fill < 1);
            tryCompare(icon, "fill", 1);
            compare(icon.font.features.salt, 10);
            compare(Object.keys(icon.font.variableAxes).length, 0);
            button.selected = false;
            tryVerify(() => icon.fill > 0 && icon.fill < 1);
            tryCompare(icon, "fill", 0);
        }

        function test_speed_and_disable() {
            const button = createTemporaryObject(action, scene);
            const shape = shapeOf(button);
            compare(shape.duration, 350);
            Appearance.animationSpeed = 2;
            compare(shape.duration, 175);
            button.selected = true;
            tryVerify(() => shape.progress > 0 && shape.progress < 1);
            Appearance.animationSpeed = 0;
            compare(shape.duration, 0);
            tryCompare(shape, "progress", 1);
            button.selected = false;
            compare(shape.progress, 0);
            button.selected = true;
            compare(shape.progress, 1);
        }

        function test_selection_motion_and_click_are_preserved() {
            const button = createTemporaryObject(action, scene, {selected: true});
            const shape = shapeOf(button);
            tryCompare(shape, "progress", 1);
            wait(450);
            const changes = createTemporaryObject(spy, scene, {target: shape, signalName: "progressChanged"});
            const paints = createTemporaryObject(spy, scene, {target: shape, signalName: "paint"});
            const clicks = createTemporaryObject(spy, scene, {target: button, signalName: "clicked"});
            const angle = shape.rotation;
            wait(200);
            compare(changes.count, 0);
            compare(paints.count, 0); // Rotation reuses the cached Canvas, not a per-frame repaint.
            verify(shape.rotation > angle);
            fuzzyCompare(shape.parent.scale, 1.08, 0.001);
            mousePress(button, button.width / 2, 40);
            tryCompare(shape.parent, "scale", 0.92);
            mouseRelease(button, button.width / 2, 40);
            compare(clicks.count, 1);
            tryCompare(shape.parent, "scale", 1.08);
            button.selected = false;
            tryCompare(shape.parent, "scale", 1);
            const stopped = shape.rotation;
            wait(100);
            compare(shape.rotation, stopped);
            const icon = find(button, child => child.text === "lock");
            compare(icon.iconSize, 40);
            compare(icon.renderType, Text.QtRendering);
            compare(icon.font.family, "Velora Session Symbols");
        }
    }
}
