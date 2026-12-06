"""Run with in-session.py in a Velora QEMU session with two enabled outputs."""
import argparse
import json
import os
from pathlib import Path
import signal
import subprocess
import time
import uuid


if not Path("/var/lib/velora-qemu-ready").exists():
    raise SystemExit("Run this input test in the disposable Velora QEMU guest")

parser = argparse.ArgumentParser()
parser.add_argument("--frames", type=Path, help="Record compositor screenshots of the cross-monitor gesture")
parser.add_argument("--shared", action="store_true", help="Exercise one common layout on every output")
parser.add_argument("--size", choices=("small", "medium", "large"), default="medium", help="Test this card size")
options = parser.parse_args()
if options.frames:
    options.frames.mkdir(parents=True, exist_ok=True)
frames = []
env = dict(os.environ, YDOTOOL_SOCKET=f"{os.environ['XDG_RUNTIME_DIR']}/ydotool.sock")
config = Path(env.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "velora/config.json"
uid = "qemu-widget-" + uuid.uuid4().hex


def run(*args):
    return subprocess.check_output(args, text=True, env=env).strip()


def ctl(*args):
    return run("hyprctl", *args)


def dispatch(code):
    ctl("dispatch", code)


def wait(probe, reason):
    until = time.monotonic() + 6
    while time.monotonic() < until:
        found = probe()
        if found:
            return found
        time.sleep(0.06)
    raise AssertionError(reason)


def change(action, **fields):
    payload = json.dumps(dict(action=action, uid=uid, **fields))
    return run("qs", "-c", "ii", "ipc", "call", "desktopWidgets", "change", payload) == "true"


def record():
    widgets = json.loads(config.read_text())["background"]["widgets"]
    key = "sharedInstances" if options.shared else "instances"
    return next((item for item in (widgets.get(key) or []) if item["uid"] == uid), None)


def feedback_present():
    layers = json.loads(ctl("-j", "layers"))
    return any(layer["namespace"] == "quickshell:widgetDrag" for output in layers.values()
               for level in output["levels"].values() for layer in level)


def point(x, y, held=False):
    if held:
        # A compositor cursor warp can move the drawn cursor without emitting the pointer-device
        # motion required by Canvas or a native drag icon. Exercise the virtual mouse itself.
        for _ in range(35):
            cursor = json.loads(ctl("-j", "cursorpos"))
            dx, dy = round(x - cursor["x"]), round(y - cursor["y"])
            if max(abs(dx), abs(dy)) <= 1:
                break
            divisor = max(1, max(abs(dx), abs(dy)) / 65)
            run("ydotool", "mousemove", "--", str(round(dx/divisor)), str(round(dy/divisor)))
            time.sleep(.025)
        else:
            raise AssertionError(("Pointer did not reach its waypoint", cursor, x, y))
        time.sleep(.06)
        return
    dispatch(f"hl.dsp.cursor.move({{x={int(x)},y={int(y)}}})")
    time.sleep(0.14)


def snapshot(label):
    if not options.frames:
        return
    image = options.frames / f"{len(frames):02d}-{label}.png"
    run("grim", "-c", "-s", "1", str(image))
    frames.append({"file": image.name, "cursor": json.loads(ctl("-j", "cursorpos"))})


def check_recorded_hotspot(monitors):
    from PIL import Image, ImageChops, ImageStat
    left = min(monitor["x"] for monitor in monitors)
    top = min(monitor["y"] for monitor in monitors)

    def title_pixels(frame):
        # The test holds the note 50 px from each edge. Sample the title inside the
        # opaque header; the wallpaper beneath the rest of the snapshot changes.
        x = frame["cursor"]["x"] - left - 50 + 20
        y = frame["cursor"]["y"] - top - 50 + 14
        with Image.open(options.frames / frame["file"]) as shot:
            return shot.crop((x-1, y-1, x+96, y+30)).convert("RGB")

    header = title_pixels(frames[0]).crop((1,1,96,30))
    for frame in frames[1:-1]:
        sample = title_pixels(frame)
        # Input is fractional. Hyprland reports integer cursor coordinates, while Qt
        # rasterizes on the nearest pixel and a scaled output can soften the same glyph.
        differences = [sum(ImageStat.Stat(ImageChops.difference(header, sample.crop((x,y,x+95,y+29)))).mean)/3
                       for x in range(3) for y in range(3)]
        assert min(differences) < 8, ("Drag image left its hotspot", frame, min(differences))


def drag(start, finish, *, super_held=True, cancel=False, record_frames=False):
    point(*start)
    if record_frames:
        snapshot("start")
    if super_held:
        run("ydotool", "key", "125:1")
        time.sleep(0.12)
    try:
        run("ydotool", "click", "0x40")
        point(start[0] + 30, start[1] + 20, held=True)
        if record_frames and options.frames:
            for step in range(1, 21):
                point(*(a + (b-a)*step/20 for a, b in zip(start, finish)), held=True)
                snapshot("drag")
        else:
            point(*finish, held=True)
        if super_held:
            wait(feedback_present, "No native drag surfaces at destination")
        if cancel:
            run("ydotool", "key", "1:1", "1:0")
    finally:
        run("ydotool", "click", "0x80")
        if super_held:
            run("ydotool", "key", "125:0")
    time.sleep(0.3)
    if record_frames:
        snapshot("released")


def local_sweep(start, output):
    """Deliver uninterrupted device motion while the compositor independently records frames."""
    point(*start)
    recorder = None
    try:
        if options.frames:
            recorder = subprocess.Popen(["wf-recorder", "-y", "-D", "--no-dmabuf", "-o", output,
                "-r", "60", "-p", "preset=ultrafast", "-f", str(options.frames / "continuous.mkv")],
                env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(.65)
        run("ydotool", "key", "125:1")
        time.sleep(.09)
        run("ydotool", "click", "0x40")
        for dx in (4, -4):
            for _ in range(55):
                run("ydotool", "mousemove", "--", str(dx), "0")
                time.sleep(.007)
            assert not feedback_present(), "An ordinary same-output drag created cross-output surfaces"
        run("ydotool", "key", "1:1", "1:0")
    finally:
        run("ydotool", "click", "0x80")
        run("ydotool", "key", "125:0")
        if recorder:
            time.sleep(.12)
            recorder.send_signal(signal.SIGINT)
            assert recorder.wait(timeout=10) == 0, "Could not capture the continuous event stream"


monitors = json.loads(ctl("-j", "monitors"))
if len(monitors) < 2:
    raise SystemExit("Enable a second monitor before running the widget drag test")
source = next(m for m in monitors if m["focused"])
destination = next(m for m in monitors if m["name"] != source["name"])
print("Testing outputs", [(m["name"], m["x"], m["y"], m["scale"]) for m in (source, destination)], flush=True)


def workspace_on(monitor, workspace):
    dispatch(f'hl.dsp.focus({{monitor={json.dumps(monitor["name"])}}})')
    dispatch(f'hl.dsp.focus({{workspace={json.dumps(workspace)}}})')


def previous_workspace(monitor):
    workspace = monitor["activeWorkspace"]
    return str(workspace["id"]) if workspace["id"] > 0 else "name:" + workspace["name"]


previously_shared = json.loads(config.read_text())["background"]["widgets"].get("sharedLayout", True)
try:
    wait(lambda: change("layout", shared=options.shared, screen=source["name"]), "Shell layout is not ready")
    workspace_on(destination, "name:" + uid + "-destination")
    workspace_on(source, "name:" + uid)
    assert change("add", type="note", screen=source["name"], x=115, y=110)
    wait(record, "The shell did not create its test note")
    if options.size != "medium":
        assert change("update", patch={"size": options.size})
    before = wait(lambda: (item := record()) and item["size"] == options.size and item, "Card size was not applied")
    start = (source["x"] + before["x"] + 50, source["y"] + before["y"] + 50)
    finish = (destination["x"] + 350, destination["y"] + 210)
    time.sleep(0.4)
    drag(start, (start[0] + 100, start[1] + 50), super_held=False)
    assert record() == before, "Plain pointer drag moved the note"
    local_sweep(start, source["name"])
    assert record() == before, "Cancelled local movement changed placement"
    drag(start, finish, cancel=True)
    assert record() == before, "Escape committed a cross-output drag"
    drag(start, finish, record_frames=True)
    expected_scope = "*" if options.shared else destination["name"]
    wait(lambda: record() != before and record()["screen"] == expected_scope, "Drop did not transfer this UID")
    after = record()
    expected_x = finish[0] - destination["x"] - (start[0] - source["x"] - before["x"])
    expected_y = finish[1] - destination["y"] - (start[1] - source["y"] - before["y"])
    assert abs(after["x"] - expected_x) <= 8 and abs(after["y"] - expected_y) <= 8, (before, after)
    if options.frames:
        (options.frames / "layout.json").write_text(json.dumps(dict(source=source, destination=destination,
            before=before, after=after, frames=frames)))
        check_recorded_hotspot(monitors)
    wait(lambda: not feedback_present(), "Drag surfaces remained after the drop")
    print("PASS ordinary input, cross-output preview, Escape and committed placement")
finally:
    change("remove")
    change("layout", shared=previously_shared, screen=source["name"])
    workspace_on(destination, previous_workspace(destination))
    workspace_on(source, previous_workspace(source))
