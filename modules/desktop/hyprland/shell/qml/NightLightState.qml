import QtQuick
import "ClockFormatting.js" as ClockFormatting
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    required property RuntimeConfig runtime

    property bool supported: runtime.nightLightControl.length > 0
    property bool active: false
    property bool busy: false
    property bool resetPending: false
    property bool resetting: false
    signal resetFinished(bool success, string reason)
    readonly property bool foregroundBusy: busy || resetPending || resetting || queuedTemperature >= 0 || Object.keys(queuedSchedule).length > 0
    property string mode: runtime.configData.nightLight.mode
    property int temperature: runtime.configData.nightLight.temperature
    property int effectiveTemperature: 6500
    property int startMinute: runtime.configData.nightLight.startMinute
    property int endMinute: runtime.configData.nightLight.endMinute
    property int days: runtime.configData.nightLight.days
    property int transitionMinutes: runtime.configData.nightLight.transitionMinutes
    property bool solarAvailable: false
    property double nextTransition: 0
    property string temporaryOverride: ""
    property var overrideFields: []
    readonly property bool modeOverridden: overrideFields.includes("mode")
    function resetMode(): void {
        change("reset-field", "mode");
    }
    property double overrideUntil: 0
    readonly property string scheduleLabel: mode === "custom" ? "Custom schedule" : mode === "solar" ? "Sunset to sunrise" : mode === "manual" ? "Manual" : "Off"
    readonly property string statusLabel: error.length > 0 ? error : scheduleLabel + (active ? " · " + effectiveTemperature + " K" : " · neutral") + (temporaryOverride.length > 0 ? " · temporary " + temporaryOverride : "") + (nextTransition > 0 ? " · next " + Qt.formatDate(new Date(nextTransition * 1000), "ddd") + ", " + ClockFormatting.wallClock(new Date(nextTransition * 1000)) : "")
    property FileView liveStatus: FileView {
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell-night-light.json"
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload();
            root.refresh();
        }
    }
    property string error: ""
    property int queuedTemperature: -1
    property var queuedSchedule: ({})
    // Apply the last requested temperature, not every intermediate key repeat.
    property Timer temperatureDebounce: Timer {
        interval: 300
        repeat: false
        onTriggered: {
            if (root.busy || root.actionProcess.running) {
                root.temperatureDebounce.restart();
                return;
            }
            if (root.queuedTemperature >= 0) {
                const target = root.queuedTemperature;
                root.queuedTemperature = -1;
                root.change("set", String(target));
            } else {
                const keys = Object.keys(root.queuedSchedule);
                if (keys.length > 0) {
                    const key = keys[0];
                    const value = root.queuedSchedule[key];
                    const pending = Object.assign({}, root.queuedSchedule);
                    delete pending[key];
                    root.queuedSchedule = pending;
                    root.change(key, String(value));
                }
            }
        }
    }
    readonly property string detail: active ? "Warm · " + temperature + "K" : "Off · " + temperature + "K"

    property StdioCollector stateOutput: StdioCollector {}
    property StdioCollector stateError: StdioCollector {}
    property bool refreshPending: false
    property Process stateProcess: Process {
        stdout: root.stateOutput
        stderr: root.stateError
        onExited: (code, status) => {
            if (root.refreshPending) {
                root.refreshPending = false;
                Qt.callLater(() => root.refresh());
            }
            if (code !== 0) {
                root.supported = false;
                root.error = "Night Light unavailable";
                return;
            }
            try {
                const data = JSON.parse(root.stateOutput.text);
                root.mode = data.mode;
                if (root.queuedTemperature < 0)
                    root.temperature = data.temperature;
                root.effectiveTemperature = data.effectiveTemperature;
                if (!("start" in root.queuedSchedule))
                    root.startMinute = data.startMinute;
                if (!("end" in root.queuedSchedule))
                    root.endMinute = data.endMinute;
                if (!("transition" in root.queuedSchedule))
                    root.transitionMinutes = data.transitionMinutes;
                root.days = data.days;
                root.solarAvailable = data.solarAvailable;
                root.nextTransition = data.nextTransition;
                root.temporaryOverride = data.override;
                root.overrideFields = Array.isArray(data.overrideFields) ? data.overrideFields : [];
                root.overrideUntil = data.until;
                root.active = data.active;
                root.supported = data.supported;
                if (!root.actionErrorPending)
                    root.error = data.error || "";
            } catch (exception) {
                root.error = "Cannot read Night Light status";
            }
        }
    }
    // Preserve action failures across their immediate status refresh.
    property bool actionErrorPending: false
    property StdioCollector actionError: StdioCollector {}
    property Process actionProcess: Process {
        stderr: root.actionError
        onExited: (code, status) => {
            root.busy = false;
            root.error = code === 0 ? "" : (root.actionError.text.trim() || "Night Light could not apply");
            root.actionErrorPending = code !== 0;
            root.refresh();
            if (root.resetting) {
                root.resetting = false;
                root.resetFinished(code === 0, root.error);
            }
            if (root.resetPending) {
                root.applyReset();
                return;
            }
            if (root.queuedTemperature >= 0 || Object.keys(root.queuedSchedule).length > 0)
                root.temperatureDebounce.restart();
        }
    }
    Component.onCompleted: refresh()
    function refresh(): void {
        if (!runtime.nightLightControl)
            return;
        if (stateProcess.running)
            refreshPending = true;
        else
            stateProcess.exec([runtime.nightLightControl, "state"]);
    }
    function change(action: string, argument: string): void {
        if (!supported || busy || resetPending || resetting || actionProcess.running)
            return;
        busy = true;
        actionErrorPending = false;
        error = "";
        actionProcess.exec(argument.length > 0 ? [runtime.nightLightControl, action, argument] : [runtime.nightLightControl, action]);
    }
    function resetToDeclared(): void {
        temperatureDebounce.stop();
        queuedTemperature = -1;
        queuedSchedule = {};
        if (resetting || resetPending)
            return;
        if (!runtime.nightLightControl) {
            resetFinished(false, "Night Light unavailable");
            return;
        }
        resetPending = true;
        if (!actionProcess.running)
            applyReset();
    }

    function applyReset(): void {
        resetPending = false;
        resetting = true;
        busy = true;
        error = "";
        actionProcess.exec([runtime.nightLightControl, "reset"]);
    }

    function setScheduleField(field: string, value: real): void {
        if (!supported || resetting || resetPending || !isFinite(value))
            return;
        if (field === "start") {
            startMinute = Math.round(runtime.bounded("nightLight", field === "start" ? "startMinute" : "endMinute", value));
            value = startMinute;
        } else if (field === "end") {
            endMinute = Math.round(runtime.bounded("nightLight", field === "start" ? "startMinute" : "endMinute", value));
            value = endMinute;
        } else if (field === "transition") {
            transitionMinutes = Math.round(runtime.bounded("nightLight", "transitionMinutes", value));
            value = transitionMinutes;
        } else {
            return;
        }
        queuedSchedule = Object.assign({}, queuedSchedule, {
            [field]: value
        });
        temperatureDebounce.restart();
    }

    function setMode(value: string): void {
        change("mode", value);
    }

    function toggle(): void {
        temperatureDebounce.stop();
        queuedTemperature = -1;
        change("toggle", "");
    }
    function adjustTemperature(delta: int): void {
        if (!supported || resetting || resetPending)
            return;
        const target = runtime.bounded("nightLight", "temperature", temperature + delta);
        if (target === temperature)
            return;
        temperature = target;
        queuedTemperature = target;
        temperatureDebounce.restart();
    }
    function setTemperature(target: real): void {
        if (!supported || !isFinite(target))
            return;
        const step = runtime.constraints.nightLight.temperature.step;
        adjustTemperature(Math.round(runtime.bounded("nightLight", "temperature", target) / step) * step - temperature);
    }
    function warmer(): void {
        adjustTemperature(-runtime.constraints.nightLight.temperature.shortcutStep);
    }
    function cooler(): void {
        adjustTemperature(runtime.constraints.nightLight.temperature.shortcutStep);
    }
}
