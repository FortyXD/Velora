pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

Singleton {
    id: root
    property int diskUsers: 0
    property int temperatureUsers: 0
    property real diskUsed: 0
    property real diskSize: 1
    property real temperature: -1
    property string sensorPath: ""
    property bool sensorChecked: false
    onTemperatureUsersChanged: {
        if (temperatureUsers && !sensorChecked) probe.running = true;
        if (!temperatureUsers) probe.running = false;
    }
    Process {
        id: probe
        command: ["sh", "-c", 'for n in k10temp coretemp zenpower cpu_thermal acpitz; do for d in /sys/class/hwmon/hwmon*; do if [ -r "$d/temp1_input" ] && [ "$(cat "$d/name")" = "$n" ]; then echo "$d/temp1_input"; exit; fi; done; done; test -r /sys/class/thermal/thermal_zone0/temp && echo /sys/class/thermal/thermal_zone0/temp']
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.temperatureUsers) return;
                root.sensorChecked = true;
                root.sensorPath = text.trim();
            }
        }
    }
    FileView {
        id: sensor
        path: root.temperatureUsers ? root.sensorPath : ""
        onLoaded: {
            const value = Number.parseInt(text());
            root.temperature = Number.isFinite(value) ? value / 1000 : -1;
        }
    }
    Timer {
        interval: Math.max(1000, Config.options.resources.updateInterval) * PowerSaving.pollingFactor
        running: root.temperatureUsers > 0 && !!root.sensorPath
        repeat: true
        onTriggered: sensor.reload()
    }
    Process {
        id: disk
        command: ["df", "-B1", "--output=used,size", "/"]
        stdout: StdioCollector {
            onStreamFinished: {
                const values = text.trim().split("\n").pop().trim().split(/\s+/).map(Number);
                if (values.length === 2 && values[1] > 0) {
                    root.diskUsed = values[0];
                    root.diskSize = values[1];
                }
            }
        }
    }
    Timer {
        interval: 30000 * PowerSaving.pollingFactor
        running: root.diskUsers > 0
        repeat: true
        triggeredOnStart: true
        onTriggered: disk.running = true
        onRunningChanged: if (!running) disk.running = false
    }
}
