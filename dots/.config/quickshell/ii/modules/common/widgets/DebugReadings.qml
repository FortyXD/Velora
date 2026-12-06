pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services

// Format the shared monitor sample for display. Missing power or timing values can occur between
// samples.
ColumnLayout {
    id: root
    required property var screens
    property bool overlay: false
    readonly property var sample: DebugMonitor.sample
    readonly property var gpus: sample?.gpus ?? []
    spacing: 4

    component Reading: Text {
        Layout.fillWidth: true
        font.family: Appearance.font.family.monospace
        font.pixelSize: Appearance.font.pixelSize.smaller
        color: Appearance.colors.colOnLayer1
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
    }

    function milliseconds(value) {
        return value == null ? "—" : Translation.tr("%1 ms").arg(value.toFixed(2));
    }
    function watts(value) {
        return Translation.tr("%1 W").arg(value.toFixed(2));
    }
    function gpuText(gpu) {
        if (gpu.asleep) return Translation.tr("Suspended");
        const fields = [];
        if (gpu.busy != null) fields.push(gpu.busy + "%");
        if (gpu.mhz != null) fields.push(Translation.tr("%1 MHz").arg(gpu.mhz.toFixed(0)));
        if (gpu.watts != null) fields.push(watts(gpu.watts));
        if (gpu.vram_used_mib != null && gpu.vram_total_mib > 0)
            fields.push(Translation.tr("%1/%2 MiB VRAM").arg(Math.round(gpu.vram_used_mib)).arg(Math.round(gpu.vram_total_mib)));
        return fields.join(" · ") || "—";
    }

    Repeater {
        model: root.screens
        ColumnLayout {
            id: display
            required property var modelData
            readonly property var timing: DebugMonitor.frames[modelData.name]
            Layout.fillWidth: true
            spacing: root.spacing
            Reading {
                objectName: "debugFrameTiming"
                font.bold: true
                text: (root.overlay ? "" : display.modelData.name + "    ")
                    + "FPS  " + (display.timing?.fps?.toFixed(2) ?? "—")
                    + "    " + Translation.tr("Frame time") + "  " + root.milliseconds(display.timing?.ms)
                    + (display.timing?.idle ? "    " + Translation.tr("No new frames") : "")
            }
            Reading {
                objectName: "debugHeldKeys"
                visible: Config.options.resources.debugShowKeys
                text: Translation.tr("Key → frame") + "  " + root.milliseconds(display.timing?.input_ms)
                    + (root.overlay ? "    " + Translation.tr("Keys") + "  " + (DebugMonitor.hud.keys || "—") : "")
            }
        }
    }
    Reading {
        visible: DebugMonitor.frameUnavailable
        text: Translation.tr("Install the Velora debug module built for this version of Hyprland.")
    }
    Reading {
        objectName: "debugSystemUsage"
        visible: !root.sample?.unavailable
        text: Translation.tr("CPU") + "  " + (root.sample?.cpu == null ? "—" : root.sample.cpu.toFixed(1) + "%")
            + "    " + Translation.tr("RAM") + "  " + (root.sample?.memory
                ? Translation.tr("%1 / %2 GiB").arg((root.sample.memory.used_kib / 1048576).toFixed(2))
                    .arg((root.sample.memory.total_kib / 1048576).toFixed(2)) : "—")
    }
    Repeater {
        model: Math.max(1, root.gpus.length)
        Reading {
            required property int index
            readonly property var gpu: root.gpus[index]
            visible: !root.sample?.unavailable
            text: "GPU " + (gpu ? gpu.name + "  " + root.gpuText(gpu) : "—")
        }
    }
    Reading {
        visible: !root.sample?.unavailable
        text: {
            const fields = [];
            if (root.sample?.battery_w != null)
                fields.push(Translation.tr("Battery power") + "  " + root.watts(root.sample.battery_w));
            if (root.sample?.package_w != null)
                fields.push(Translation.tr("CPU package power") + "  " + root.watts(root.sample.package_w));
            return fields.join(" · ") || Translation.tr("Power draw") + "  —";
        }
    }
}
