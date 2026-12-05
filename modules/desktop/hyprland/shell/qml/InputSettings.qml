pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

Column {
    id: panel
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property bool engaged: false
    property var values: ({})
    property var overrides: ({})
    property var devices: ({})
    property real zoom: 1
    property string feedback: ""
    property string operation: "status"
    readonly property bool busy: worker.running
    readonly property bool foregroundBusy: busy && operation !== "status"
    readonly property bool hasTouchpad: (devices.touchpads || []).length > 0
    readonly property var numericEntries: [
        {
            key: "sensitivity",
            title: "Pointer sensitivity",
            action: "InputSettings.speed",
            min: -1,
            max: 1,
            step: 0.05
        },
        {
            key: "repeat_rate",
            title: "Keyboard repeat",
            action: "InputSettings.repeatRate",
            min: 20,
            max: 80,
            step: 1,
            unit: " Hz"
        },
        {
            key: "repeat_delay",
            title: "Repeat delay",
            action: "InputSettings.repeatDelay",
            min: 150,
            max: 1000,
            step: 1,
            unit: " ms"
        },
        {
            key: "scroll_factor",
            title: "Touchpad scroll",
            action: "InputSettings.scrollFactor",
            min: 0.1,
            max: 3,
            step: 0.05,
            touchpad: true
        },
        {
            key: "workspace_swipe_distance",
            title: "Workspace swipe",
            action: "InputSettings.gestureDistance",
            min: 100,
            max: 1000,
            step: 1,
            unit: " px",
            touchpad: true
        }
    ]
    readonly property var availableNumeric: numericEntries.filter(item => !item.touchpad || hasTouchpad)
    readonly property var toggleEntries: [
        {
            key: "accel_profile",
            title: "Pointer acceleration",
            action: "InputSettings.acceleration"
        },
        {
            key: "natural_scroll",
            title: "Natural scrolling",
            action: "InputSettings.naturalScroll",
            touchpad: true
        },
        {
            key: "tap_to_click",
            title: "Tap to click",
            action: "InputSettings.tapToClick",
            touchpad: true
        }
    ]
    readonly property var availableToggles: toggleEntries.filter(item => !item.touchpad || hasTouchpad)
    signal keyboardRequested

    width: parent.width
    spacing: theme.spacing3
    onEngagedChanged: if (engaged)
        refresh()
    function value(key: string, fallback = 0): var {
        return values[key] === null || values[key] === undefined ? fallback : values[key];
    }
    function run(command: string, args = []): void {
        if (!runtime.inputSettings || busy)
            return;
        operation = command;
        feedback = command === "status" ? "" : "Applying native input setting…";
        worker.exec([runtime.inputSettings, command, ...args]);
    }
    function refresh(): void {
        run("status");
    }
    function set(key: string, next: var): void {
        run("set", [key, JSON.stringify(next)]);
    }
    function magnify(delta: real): void {
        run("zoom", [String(Math.max(1, Math.min(4, Math.round((zoom + delta) * 4) / 4)))]);
    }
    function toggle(key: string): void {
        if (key === "accel_profile")
            set(key, value(key, "flat") === "flat" ? "adaptive" : "flat");
        else
            set(key, !value(key));
    }
    function cancelNested(): bool {
        for (let index = 0; index < numberChoices.count; index++) {
            const choice = numberChoices.itemAt(index) as ShellEditableAction;
            if (choice?.editing)
                return choice.cancel();
        }
        return false;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        for (let index = 0; index < numberChoices.count; index++) {
            const choice = numberChoices.itemAt(index) as ShellEditableAction;
            if (choice?.editing)
                return false;
        }
        if (runtime.shellMatchesHint("InputSettings.refresh", key, modifiers)) {
            if (!autoRepeat)
                refreshAction.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("InputSettings.defaults", key, modifiers)) {
            if (!autoRepeat)
                restoreAction.trigger();
            return true;
        }
        if (runtime.shellMatchesHint("InputSettings.zoomIn", key, modifiers) || runtime.shellMatchesHint("InputSettings.zoomOut", key, modifiers) || runtime.shellMatchesHint("InputSettings.zoomReset", key, modifiers)) {
            if (!autoRepeat)
                (runtime.shellMatchesHint("InputSettings.zoomIn", key, modifiers) ? zoomInAction : runtime.shellMatchesHint("InputSettings.zoomOut", key, modifiers) ? zoomOutAction : zoomResetAction).trigger();
            return true;
        }
        for (let index = 0; index < availableNumeric.length; index++) {
            if (runtime.shellMatchesHint(availableNumeric[index].action, key, modifiers)) {
                if (!autoRepeat)
                    (numberChoices.itemAt(index) as ShellEditableAction)?.beginEdit();
                return true;
            }
        }
        for (let index = 0; index < availableToggles.length; index++) {
            if (runtime.shellMatchesHint(availableToggles[index].action, key, modifiers)) {
                if (!autoRepeat)
                    (toggleChoices.itemAt(index) as ShellAction)?.trigger();
                return true;
            }
        }
        return false;
    }
    Process {
        id: worker
        stdout: StdioCollector {
            id: output
        }
        stderr: StdioCollector {
            id: errors
        }
        onExited: (exitCode, exitStatus) => {
            if (!panel.engaged)
                return;
            if (exitCode !== 0) {
                panel.feedback = errors.text.trim().slice(0, 160) || "Input operation failed";
                return;
            }
            try {
                const state = JSON.parse(output.text);
                panel.values = state.values || {};
                panel.overrides = state.overrides || {};
                panel.devices = state.devices || {};
                panel.zoom = Number.isFinite(state.zoom) ? state.zoom : 1;
                panel.feedback = panel.operation === "status" ? "" : "Native settings confirmed";
            } catch (_) {
                panel.feedback = "Invalid native input readback";
            }
        }
    }
    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Cursor magnifier"
        detail: "Hyprland pointer zoom · session-only · 1× restores the whole screen"
        Row {
            width: parent.width
            spacing: panel.theme.spacing2
            ShellAction {
                id: zoomOutAction
                width: (parent.width - parent.spacing * 2) / 3
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Zoom out"
                shortcut: panel.runtime.shellHint("InputSettings.zoomOut")
                enabled: !panel.busy && panel.zoom > 1
                onActivated: panel.magnify(-0.25)
            }
            ShellAction {
                id: zoomInAction
                width: (parent.width - parent.spacing * 2) / 3
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Zoom " + Number(panel.zoom.toFixed(2)) + "×"
                shortcut: panel.runtime.shellHint("InputSettings.zoomIn")
                enabled: !panel.busy && panel.zoom < 4
                onActivated: panel.magnify(0.25)
            }
            ShellAction {
                id: zoomResetAction
                width: (parent.width - parent.spacing * 2) / 3
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Reset zoom"
                shortcut: panel.runtime.shellHint("InputSettings.zoomReset")
                enabled: !panel.busy && panel.zoom > 1
                onActivated: panel.run("zoom", ["1"])
            }
        }
    }
    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Pointer, keyboard & gestures"
        detail: (panel.devices.mice || []).length + " pointers · " + (panel.devices.keyboards || []).length + " keyboards · " + (panel.devices.touchpads || []).length + " touchpads"
        Grid {
            width: parent.width
            columns: 2
            columnSpacing: panel.theme.spacing2
            rowSpacing: panel.theme.spacing2
            Repeater {
                id: numberChoices
                model: panel.availableNumeric
                delegate: ShellEditableAction {
                    required property var modelData
                    width: (parent.width - panel.theme.spacing2) / 2
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    title: modelData.title
                    readbackText: modelData.title + " · " + Number(panel.value(modelData.key).toFixed(2)) + (modelData.unit || "")
                    editShortcut: panel.runtime.shellHint(modelData.action)
                    value: panel.value(modelData.key)
                    minimum: modelData.min
                    maximum: modelData.max
                    wholeNumber: modelData.step === 1
                    unit: modelData.unit || ""
                    onValueCommitted: next => panel.set(modelData.key, modelData.step === 1 ? Math.round(next) : Number(next.toFixed(2)))
                    onEditEnded: panel.keyboardRequested()
                }
            }
            Repeater {
                id: toggleChoices
                model: panel.availableToggles
                delegate: ShellAction {
                    required property var modelData
                    width: (parent.width - panel.theme.spacing2) / 2
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    title: modelData.title + " · " + (modelData.key === "accel_profile" ? panel.value(modelData.key, "flat") : panel.value(modelData.key) ? "On" : "Off")
                    shortcut: panel.runtime.shellHint(modelData.action)
                    active: modelData.key !== "accel_profile" && panel.value(modelData.key) === true
                    enabled: !panel.busy
                    onActivated: panel.toggle(modelData.key)
                }
            }
        }
        ShellText {
            visible: !panel.hasTouchpad
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "Touchpad and workspace-swipe controls appear when Hyprland detects a touchpad."
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
    }
    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Input configuration"
        Row {
            width: parent.width
            spacing: panel.theme.spacing2
            ShellAction {
                id: refreshAction
                width: (parent.width - parent.spacing) / 2
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Refresh devices"
                shortcut: panel.runtime.shellHint("InputSettings.refresh")
                enabled: !panel.busy
                onActivated: panel.refresh()
            }
            ShellAction {
                id: restoreAction
                width: (parent.width - parent.spacing) / 2
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Restore Nix defaults"
                shortcut: panel.runtime.shellHint("InputSettings.defaults")
                enabled: !panel.busy && Object.keys(panel.overrides).length > 0
                onActivated: panel.run("reset")
            }
        }
        ShellText {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: panel.busy ? "Reading compositor input state…" : panel.feedback || "Native values are read back; persistent changes override only their declared settings"
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
    }
}
