import QtQuick
import QtTest

TestCase {
    name: "WindowThumbnails"
    width: 640; height: 480
    visible: true
    when: windowShown
    Component { id: sourceFactory; QtObject { property string appId: "test"; property string windowId; property var windowSize: [1920,1080]; signal closed() } }
    Component { id: thumbnailFactory; WindowThumbnail { width: 320; height: 180 } }
    Component { id: spyFactory; SignalSpy {} }
    Component { id: poolFactory; WindowPreviewPool {} }
    function init() {
        GlobalStates.screenLocked = true;
        WindowPreviews.preload = false;
        Quickshell.screens = [{devicePixelRatio: 1}];
        ToplevelManager.toplevels.values = [];
        ToplevelManager.activeToplevel = null;
        WindowPreviewPolicy.compositorVersion = "";
        HyprlandData.identifier = "";
        WindowPreviews.cacheLifetime = 30000;
        GlobalStates.screenLocked = false;
    }
    function makePreview() {
        const source = createTemporaryObject(sourceFactory, this);
        return createTemporaryObject(thumbnailFactory, this, {toplevel: source});
    }
    function test_unsafe_and_unknown_versions_never_start_capture() {
        const view = makePreview();
        const backend = findChild(view, "captureBackend");
        for (const text of ["", "not-json", "{}", '{"version":"0.57.0"}', '{"tag":"v0.57.0"}']) {
            WindowPreviewPolicy.readVersion(text);
            view.captureFrame();
            compare(backend.requests, 0);
            verify(!view.capturing);
            verify(view.implicitWidth > 0 && view.implicitHeight > 0);
        }
    }
    function test_external_capture_tracks_stable_id_and_lock() {
        WindowPreviewPolicy.compositorVersion = "0.57.0";
        HyprlandData.identifier = "ab12";
        const view = makePreview();
        const backend = findChild(view, "captureBackend");
        tryVerify(() => view.subscription > 0);
        compare(Object.keys(WindowPreviews.subscriptions).length, 1, "construction must not orphan an early subscription");
        compare(backend.requests, 0);
        GlobalStates.screenLocked = true;
        tryCompare(view, "subscription", 0);
        compare(Object.keys(WindowPreviews.subscriptions).length, 0);
        GlobalStates.screenLocked = false;
        tryVerify(() => view.subscription > 0);
        view.toplevel.closed();
        tryCompare(view, "subscription", 0);
    }
    function test_close_stops_capture_before_object_destruction() {
        WindowPreviewPolicy.readVersion('{"version":"0.56.2"}');
        const view = makePreview();
        const backend = findChild(view, "captureBackend");
        tryVerify(() => view.capturing);
        view.captureFrame();
        verify(backend.requests > 0);
        const requests = backend.requests;
        view.toplevel.closed();
        compare(backend.captureSource, null);
        view.captureFrame();
        compare(backend.requests, requests);
        view.visible = false; view.visible = true;
        verify(!view.capturing, "a closed handle must not be reused after reopening");
        view.toplevel = createTemporaryObject(sourceFactory, this);
        tryVerify(() => view.capturing);
    }
    function test_external_frame_replacement_never_shows_fallback_or_changes_geometry() {
        WindowPreviewPolicy.compositorVersion = "0.57.0";
        HyprlandData.identifier = "ab12";
        const view = makePreview();
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("frame-red.png"), width:280, height:140}});
        tryVerify(() => view.hasContent);
        const spy = createTemporaryObject(spyFactory, this, {target:view, signalName:"hasContentChanged"});
        const token = view.subscription;
        view.live = false;
        view.constraintSize = Qt.size(280, 160);
        compare(view.subscription, token, "settings changes must update the subscription in place");
        compare(WindowPreviews.subscriptions[token].live, false);
        compare(WindowPreviews.subscriptions[token].height, WindowPreviews.thumbnailLimit.height);
        verify(view.hasContent, "settings changes must retain the displayed frame");
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("frame-blue.png"), width:280, height:140}});
        wait(150);
        compare(spy.count, 0, "Image.Loading must not replace the displayed frame with the fallback");
        compare(view.implicitWidth, 280);
        compare(view.implicitHeight, 140);
        const pixels = grabImage(view);
        compare(pixels.blue(160, 90), 255);
        compare(pixels.red(160, 90), 0);
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("missing-frame.png"), width:280, height:140}});
        wait(150);
        verify(view.hasContent, "a failed decode must preserve the last complete frame");
        compare(spy.count, 0);
        const retained = grabImage(view);
        compare(retained.blue(160, 90), 255);
        compare(retained.red(160, 90), 0);
        view.visible = false;
        tryVerify(() => !view.hasContent);
    }
    function test_shared_frame_survives_subscriber_changes_and_rejects_closed_windows() {
        const first = WindowPreviews.acquire("ab12", 280, 180, true, false);
        const second = WindowPreviews.acquire("ab12", 280, 180, true, false);
        const generation = WindowPreviews.subscriptions[first].generation;
        WindowPreviews.handle(JSON.stringify({event:"frame", id:"ab12", generation, path:"/frame.png", revision:"1", width:280, height:140}));
        verify(WindowPreviews.frames.ab12);
        WindowPreviews.update(first, "cd34", 280, 180, true, false);
        verify(WindowPreviews.frames.ab12, "another subscriber still needs this frame");
        WindowPreviews.release(second);
        verify(!WindowPreviews.frames.ab12);
        const reopened = WindowPreviews.acquire("ab12", 280, 180, true, false);
        WindowPreviews.handle(JSON.stringify({event:"frame", id:"ab12", generation, path:"/late.png", revision:"2", width:280, height:140}));
        verify(!WindowPreviews.frames.ab12, "late closed-window results must be discarded");
        WindowPreviews.release(first);
        WindowPreviews.release(reopened);
    }
    function test_hidden_parent_and_missing_source_stop_capture() {
        WindowPreviewPolicy.readVersion('{"version":"0.56.2"}');
        const container = createTemporaryQmlObject('import QtQuick; Item {}', this);
        const view = createTemporaryObject(thumbnailFactory, container, {toplevel: createTemporaryObject(sourceFactory, this)});
        tryVerify(() => view.capturing);
        container.visible = false;
        tryVerify(() => !view.capturing);
        container.visible = true;
        tryVerify(() => view.capturing);
        view.toplevel = null;
        verify(!view.capturing);
    }
    function test_new_surface_can_paint_cached_pixels_before_a_fresh_capture() {
        WindowPreviewPolicy.compositorVersion = "0.57.0";
        HyprlandData.identifier = "ab12";
        const source = createTemporaryObject(sourceFactory, this);
        const first = createTemporaryObject(thumbnailFactory, this, {toplevel:source});
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("frame-red.png"), width:280, height:140}});
        tryVerify(() => first.hasContent);
        first.visible = false;
        compare(Object.keys(WindowPreviews.subscriptions).length, 0);
        verify(!WindowPreviews.frames.ab12);
        first.destroy();
        wait(0);

        const next = createTemporaryObject(thumbnailFactory, this, {toplevel:source});
        verify(next.hasContent, "a different delegate must be ready on its first render");
        compare(grabImage(next).red(160, 90), 255);
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("frame-blue.png"), width:280, height:140}});
        tryVerify(() => grabImage(next).blue(160, 90) === 255);
        next.visible = false;
        source.closed();
        verify(!WindowPreviews.cached(source, "ab12"));
        verify(!next.hasContent);
    }
    function test_cache_is_bounded_expires_and_drops_locked_or_recycled_handles() {
        const frame = {source:Qt.resolvedUrl("frame-red.png"), width:280, height:140};
        const windows = [];
        WindowPreviews.cacheLifetime = 120;
        for (let i = 0; i < 10; i++) {
            const window = createTemporaryObject(sourceFactory, this);
            windows.push(window);
            WindowPreviews.remember(window, String(i), frame);
        }
        compare(WindowPreviews.recent.length, 8);
        verify(!WindowPreviews.cached(windows[0], "0"));
        verify(!WindowPreviews.cached(windows[9], "8"));
        verify(WindowPreviews.cached(windows[2], "2"));
        tryCompare(WindowPreviews, "recent", []);
        WindowPreviews.remember(windows[9], "9", frame);
        GlobalStates.screenLocked = true;
        compare(WindowPreviews.recent.length, 0);
        GlobalStates.screenLocked = false;
        verify(!WindowPreviews.cached(windows[9], "9"));
    }
    function warmRequest() {
        return Object.values(WindowPreviews.subscriptions).find(item => item.priority < 0);
    }
    function provideFrame(request, file, width = 280, height = 140) {
        const path = Qt.resolvedUrl(file).toString().slice("file://".length);
        WindowPreviews.handle(JSON.stringify({event:"frame", id:request.id, generation:request.generation,
            path, revision:request.generation, width, height}));
    }
    function test_monitor_tiles_share_live_frames() {
        WindowPreviewPolicy.compositorVersion = "0.57.2";
        const owner = createTemporaryObject(sourceFactory, this, {windowId:"ab"});
        const left = createTemporaryObject(thumbnailFactory, this, {toplevel:owner, sharedCapture:true});
        const right = createTemporaryObject(thumbnailFactory, this, {toplevel:owner, sharedCapture:true});
        const request = WindowPreviews.subscriptions[left.subscription];
        compare(WindowPreviews.subscriptions[right.subscription].generation, request.generation);
        compare(findChild(left, "captureBackend").requests + findChild(right, "captureBackend").requests, 0);
        provideFrame(request, "frame-red.png");
        tryVerify(() => left.hasContent && right.hasContent);
        compare(grabImage(left).red(160, 90), 255);
        compare(grabImage(right).red(160, 90), 255);
        left.visible = false;
        verify(right.hasContent && WindowPreviews.wanted);
        right.visible = false;
        verify(!WindowPreviews.wanted);
    }
    function test_resident_native_grab_has_a_physical_pixel_limit_data() {
        return [{tag:"resident", preload:true}, {tag:"on-demand", preload:false}];
    }
    function test_resident_native_grab_has_a_physical_pixel_limit(data) {
        WindowPreviews.preload = data.preload;
        WindowPreviewPolicy.compositorVersion = "0.57.2";
        const view = makePreview();
        view.constraintSize = Qt.size(140, 78);
        tryVerify(() => !!WindowPreviews.recent[0]?.grab);
        const holder = WindowPreviews.recent[0];
        compare(holder.owner, view.toplevel);
        verify(holder.grab.saveToFile(Qt.resolvedUrl("native-size.png").toString().slice("file://".length)));
    }
    function test_preload_tracks_highest_display_scale() {
        const owner = createTemporaryObject(sourceFactory, this, {windowId:"ab"});
        ToplevelManager.toplevels.values = [owner];
        WindowPreviews.preload = true;
        tryVerify(() => !!warmRequest());
        provideFrame(warmRequest(), "frame-detail.png", 720, 405);
        tryCompare(WindowPreviews, "wanted", false);
        Quickshell.screens = [{devicePixelRatio:1}, {devicePixelRatio:3}];
        tryVerify(() => !!warmRequest());
        compare([warmRequest().width, warmRequest().height], [1024, 768]);
        provideFrame(warmRequest(), "frame-large.png", 1024, 576);
        tryCompare(WindowPreviews, "wanted", false);
        const view = createTemporaryObject(thumbnailFactory, this, {toplevel:owner, cacheOnly:true});
        verify(view.hasContent);
        compare([view.displayedFrame.width, view.displayedFrame.height], [1024, 576]);
    }
    function test_resized_window_keeps_original_detail_until_new_pixels_arrive() {
        const owner = createTemporaryObject(sourceFactory, this, {windowId:"ab", windowSize:[280,140]});
        ToplevelManager.toplevels.values = [owner];
        WindowPreviews.preload = true;
        tryVerify(() => !!warmRequest());
        provideFrame(warmRequest(), "frame-red.png", 280, 140);
        tryCompare(WindowPreviews, "wanted", false);
        owner.windowSize = [1920,1080];
        tryVerify(() => warmRequest()?.sourceWidth === 1920);
        const view = createTemporaryObject(thumbnailFactory, this, {toplevel:owner, cacheOnly:true});
        verify(view.hasContent);
        compare(view.displayedImage.width, 280 / view.Screen.devicePixelRatio);
        provideFrame(warmRequest(), "frame-detail.png", 720, 405);
        tryCompare(WindowPreviews, "wanted", false);
        tryVerify(() => view.displayedFrame.width === 720);
        compare(view.displayedImage.width, view.width);
    }
    function test_bar_dock_and_switcher_share_first_frame_detail_data() {
        return [{tag:"resident", preload:true}, {tag:"on-demand", preload:false}];
    }
    function test_bar_dock_and_switcher_share_first_frame_detail(data) {
        WindowPreviews.preload = data.preload;
        WindowPreviewPolicy.compositorVersion = "0.57.0";
        const owner = createTemporaryObject(sourceFactory, this, {windowId:"ab"});
        const sizes = [Qt.size(140, 78), Qt.size(280, 180), Qt.size(228, 136)];
        for (let i = 0; i < sizes.length; ++i) {
            const size = sizes[i];
            const view = createTemporaryObject(thumbnailFactory, this, {
                toplevel:owner, constraintSize:size, width:size.width, height:size.height
            });
            const request = WindowPreviews.subscriptions[view.subscription];
            compare([request.width, request.height], [720, 720]);
            let first;
            if (i > 0) {
                verify(view.hasContent, "the first paint must already contain the detailed thumbnail");
                compare(view.displayedFrame.width, 720);
                first = grabImage(view);
            }
            provideFrame(request, "frame-detail.png", 720, 405);
            tryVerify(() => view.displayedFrame === WindowPreviews.frames.ab);
            if (first) verify(first.equals(grabImage(view)), "fine detail must survive the handoff to live capture");
            view.visible = false;
        }
    }
    function test_preload_all_windows_before_first_use_and_release_capture() {
        const windows = [];
        for (let i = 1; i <= 12; ++i)
            windows.push(createTemporaryObject(sourceFactory, this, {windowId:i.toString(16)}));
        ToplevelManager.toplevels.values = windows;
        WindowPreviews.cacheLifetime = 40;
        WindowPreviews.preload = true;
        for (const window of windows) {
            tryVerify(() => warmRequest()?.id === window.windowId);
            const request = warmRequest();
            compare(request.live, false);
            compare([request.width, request.height], [720, 720]);
            provideFrame(request, "frame-red.png");
        }
        tryCompare(WindowPreviews, "wanted", false);
        wait(100);
        compare(WindowPreviews.recent.length, 12);
        for (const source of windows)
            verify(WindowPreviews.cached(source, source.windowId));

        WindowPreviewPolicy.compositorVersion = "0.57.0";
        const view = createTemporaryObject(thumbnailFactory, this, {toplevel:windows[0], cacheOnly:true});
        verify(view.hasContent, "a minimized window can paint on first render without a live capture");
        verify(!WindowPreviews.wanted);
        compare(grabImage(view).red(160, 90), 255);
        windows[0].closed();
        tryVerify(() => !view.hasContent);
        compare(WindowPreviews.recent.length, 11);
        WindowPreviews.preload = false;
        compare(WindowPreviews.recent.length, 0);
        verify(!WindowPreviews.wanted);
    }
    function test_preload_refresh_lock_optout_and_late_ids() {
        const first = createTemporaryObject(sourceFactory, this);
        const second = createTemporaryObject(sourceFactory, this, {windowId:"b"});
        ToplevelManager.toplevels.values = [first];
        WindowPreviews.preload = true;
        wait(20);
        verify(!WindowPreviews.wanted);
        first.windowId = "a";
        tryVerify(() => warmRequest()?.id === "a");
        provideFrame(warmRequest(), "frame-red.png");
        tryCompare(WindowPreviews, "wanted", false);
        ToplevelManager.activeToplevel = first;
        ToplevelManager.toplevels.values = [first, second];
        tryVerify(() => warmRequest()?.id === "b");
        provideFrame(warmRequest(), "frame-red.png");
        tryCompare(WindowPreviews, "wanted", false);
        ToplevelManager.activeToplevel = second;
        tryVerify(() => warmRequest()?.id === "a");
        provideFrame(warmRequest(), "frame-large.png", 1024, 576);
        tryCompare(WindowPreviews, "wanted", false);
        const cached = WindowPreviews.cached(first, "a");
        compare([cached.width, cached.height], [720, 405]);
        const preview = createTemporaryObject(thumbnailFactory, this, {toplevel:first, cacheOnly:true});
        verify(preview.hasContent, "resized decodes use the same pixmap key on first render");

        ToplevelManager.activeToplevel = first;
        tryVerify(() => warmRequest()?.id === "b");
        const stale = warmRequest();
        GlobalStates.screenLocked = true;
        provideFrame(stale, "frame-blue.png");
        compare(WindowPreviews.recent.length, 0);
        verify(!WindowPreviews.wanted);
        verify(!preview.hasContent);
        GlobalStates.screenLocked = false;
        tryVerify(() => !!warmRequest());
        const interrupted = warmRequest();
        WindowPreviews.preload = false;
        provideFrame(interrupted, "frame-blue.png");
        compare(WindowPreviews.recent.length, 0);
        verify(!WindowPreviews.wanted);
        WindowPreviews.preload = true;
        tryVerify(() => !!warmRequest());
        const closing = warmRequest();
        const owner = [first,second].find(window => window.windowId === closing.id);
        owner.closed();
        ToplevelManager.toplevels.values = [first,second].filter(window => window !== owner);
        provideFrame(closing, "frame-red.png");
        verify(!WindowPreviews.cached(owner, closing.id));
        tryVerify(() => warmRequest()?.id === ToplevelManager.toplevels.values[0].windowId);
    }
    function test_unavailable_window_yields_to_other_thumbnails() {
        const first = createTemporaryObject(sourceFactory, this, {windowId:"a"});
        const second = createTemporaryObject(sourceFactory, this, {windowId:"b"});
        ToplevelManager.toplevels.values = [first, second];
        WindowPreviews.preload = true;
        tryVerify(() => warmRequest()?.id === "a");
        WindowPreviews.handle(JSON.stringify({event:"error", id:"a"}));
        tryVerify(() => warmRequest()?.id === "b");
        provideFrame(warmRequest(), "frame-red.png");
        tryVerify(() => warmRequest()?.id === "a");
        provideFrame(warmRequest(), "frame-blue.png");
        tryCompare(WindowPreviews, "wanted", false);
        compare(WindowPreviews.recent.length, 2);
    }
    function test_every_card_is_available_while_its_thumbnail_is_pending() {
        const browser = createTemporaryObject(sourceFactory, this);
        const terminal = createTemporaryObject(sourceFactory, this);
        ToplevelManager.toplevels.values = [browser, terminal];
        const pool = createTemporaryObject(poolFactory, this, {active:true, current:[browser,terminal]});
        compare(pool.windows, [browser,terminal]);
        pool.current = [terminal];
        compare(pool.windows, [terminal]);
        GlobalStates.screenLocked = true;
        compare(pool.windows.length, 0);
        GlobalStates.screenLocked = false;
        ToplevelManager.toplevels.values = [browser];
        compare(pool.windows.length, 0);
        pool.active = false;
        pool.current = [browser];
        compare(pool.windows.length, 0);
    }
    function test_preparation_captures_without_showing_a_placeholder() {
        WindowPreviewPolicy.compositorVersion = "0.57.0";
        HyprlandData.identifier = "ab12";
        const backdrop = createTemporaryQmlObject('import QtQuick; Rectangle {width:320; height:180; color:"#12ab34"}', this);
        const view = createTemporaryObject(thumbnailFactory, backdrop, {
            toplevel:createTemporaryObject(sourceFactory, this), showFallback:false});
        waitForRendering(backdrop);
        const empty = grabImage(backdrop);
        compare(empty.red(160, 90), 0x12, "no background tile or icon while the first image is missing");
        compare(empty.green(160, 90), 0xab);
        compare(empty.blue(160, 90), 0x34);
        view.visible = false;
        view.preparing = true;
        verify(view.capturing, "prepare must work before the popup becomes visible");
        verify(view.subscription > 0);
        WindowPreviews.frames = ({ab12: {source: Qt.resolvedUrl("frame-blue.png"), width:280, height:140}});
        tryVerify(() => view.hasContent);
        view.visible = true;
        compare(grabImage(view).blue(160, 90), 255);
        view.preparing = false;
        view.visible = false;
        compare(view.subscription, 0);
        verify(!view.hasContent);
    }
}
