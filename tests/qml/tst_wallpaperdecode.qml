import QtQuick
import QtTest

Item {
    width: 800; height: 600
    WallpaperFader { id: fader; width: 344; height: 144; duration: 0 }
    TestCase {
        name: "WallpaperDecode"
        when: windowShown
        function init() {
            fader.clear();
            fader.width = 344; fader.height = 144;
            fader.devicePixelRatio = 1;
            fader.zoom = 1.07;
        }
        function ready() { tryVerify(() => fader.current !== null && fader.current.status === Image.Ready); }
        function covers(picture) {
            verify(picture.width >= fader.width && picture.height >= fader.height);
            verify(picture.smooth);
        }
        function test_small_raster_data() {
            // Proportional 1/10 scenes exercise the same cover ratios as the real displays.
            return [{tag: "ultrawide", w: 344, h: 144, dpr: 1},
                    {tag: "fractional", w: 151.2, h: 100.8, dpr: 5 / 3}];
        }
        function test_small_raster(data) {
            fader.width = data.w; fader.height = data.h; fader.devicePixelRatio = data.dpr;
            fader.show(Qt.resolvedUrl("small.png").toString(), 256, 144);
            ready();
            compare(fader.current.sourceSize, Qt.size(256, 144));
            covers(fader.current);
        }
        function test_large_raster_downsamples_and_reacts() {
            fader.zoom = 1;
            fader.width = 200; fader.height = 150;
            fader.show(Qt.resolvedUrl("large.png").toString(), 800, 600);
            ready();
            compare(fader.current.sourceSize, Qt.size(200, 150));
            fader.devicePixelRatio = 2;
            tryCompare(fader.current, "sourceSize", Qt.size(400, 300));
            fader.width = 1000;
            tryCompare(fader.current, "sourceSize", Qt.size(800, 600));
            covers(fader.current);
        }
        function test_zoom_crosses_native_limit_without_changing_cover() {
            fader.width = 200; fader.height = 150; fader.zoom = 1;
            fader.show(Qt.resolvedUrl("large.png").toString(), 800, 600);
            ready();
            compare(fader.current.sourceSize, Qt.size(200, 150));
            fader.zoom = 5;
            tryCompare(fader.current, "sourceSize", Qt.size(800, 600));
            compare(fader.current.width, 1000);
            compare(fader.current.height, 750);
            covers(fader.current);
            fader.zoom = 1;
            tryCompare(fader.current, "sourceSize", Qt.size(200, 150));
            compare(fader.current.width, 200);
            compare(fader.current.height, 150);
        }
        function test_preloaded_layer_keeps_its_own_limit() {
            fader.show(Qt.resolvedUrl("small.png").toString(), 256, 144);
            ready();
            const current = fader.current;
            fader.preload(Qt.resolvedUrl("large.png").toString(), 800, 600);
            tryVerify(() => fader.preloaded !== null && fader.preloaded.status === Image.Ready);
            fader.devicePixelRatio = 2;
            compare(current.sourceSize, Qt.size(256, 144));
            const ahead = fader.preloaded;
            verify(ahead.sourceSize.width > 256 && ahead.sourceSize.width <= 800);
            covers(current); covers(ahead);
            tryCompare(ahead, "status", Image.Ready);
            fader.show(ahead.path, 800, 600);
            tryCompare(fader, "current", ahead);
            ready();
        }
        function test_vector_rasterizes_at_output_resolution() {
            fader.width = 200; fader.height = 150; fader.zoom = 1;
            fader.devicePixelRatio = 2;
            fader.show(Qt.resolvedUrl("vector.svg").toString(), 16, 16);
            ready();
            verify(fader.current.scalableSource);
            compare(fader.current.sourceSize, Qt.size(400, 400));
            covers(fader.current);
        }
    }
}
