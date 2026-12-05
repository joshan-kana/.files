pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons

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
    property bool zoomAvailable: false
    property string feedback: ""
    property string operation: "status"
    readonly property bool busy: worker.running
    readonly property bool foregroundBusy: busy && operation !== "status"
    readonly property bool hasTouchpad: (devices.touchpads || []).length > 0
    readonly property real groupMinimumWidth: theme.fontSize(365)
    readonly property bool dualColumn: width >= groupMinimumWidth * 2 + theme.spacing3
    readonly property var numericEntries: [
        {
            key: "sensitivity",
            title: "Sensitivity",
            action: "InputSettings.speed",
            group: "pointer",
            min: -1,
            max: 1,
            step: 0.05
        },
        {
            key: "repeat_rate",
            title: "Repeat rate",
            action: "InputSettings.repeatRate",
            group: "keyboard",
            min: 20,
            max: 80,
            step: 1,
            unit: "Hz"
        },
        {
            key: "repeat_delay",
            title: "Repeat delay",
            action: "InputSettings.repeatDelay",
            group: "keyboard",
            min: 150,
            max: 1000,
            step: 1,
            unit: "ms"
        },
        {
            key: "scroll_factor",
            title: "Scroll speed",
            action: "InputSettings.scrollFactor",
            group: "touchpad",
            min: 0.1,
            max: 3,
            step: 0.05
        },
        {
            key: "workspace_swipe_distance",
            title: "Workspace swipe distance",
            action: "InputSettings.gestureDistance",
            group: "touchpad",
            min: 100,
            max: 1000,
            step: 1,
            unit: "px"
        }
    ]
    signal keyboardRequested

    width: parent.width
    spacing: theme.spacing3
    onEngagedChanged: if (engaged)
        refresh()

    function value(key: string, fallback = 0): var {
        return valueAvailable(key) ? values[key] : fallback;
    }
    function valueAvailable(key: string): bool {
        return values[key] !== null && values[key] !== undefined;
    }
    function overridden(key: string): bool {
        return Object.prototype.hasOwnProperty.call(overrides, key);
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
    function resetField(key: string): void {
        run("set", [key, "default"]);
    }
    function magnify(delta: real): void {
        if (zoomAvailable)
            run("zoom", [String(Number(Math.max(1, Math.min(4, zoom + delta)).toFixed(2)))]);
    }
    function toggle(key: string): void {
        if (!valueAvailable(key))
            return;
        if (key === "accel_profile")
            set(key, value(key) === "flat" ? "adaptive" : "flat");
        else
            set(key, !value(key));
    }
    function numericControls(): var {
        const controls = [];
        for (const repeater of [pointerNumbers, keyboardNumbers, touchpadNumbers]) {
            for (let index = 0; index < repeater.count; index++)
                controls.push(repeater.itemAt(index));
        }
        return controls;
    }
    function cancelNested(): bool {
        if (zoomStepper.cancelEdit())
            return true;
        for (const control of numericControls()) {
            if (control?.editing)
                return control.cancel();
        }
        return false;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (zoomStepper.editing || numericControls().some(control => control?.editing))
            return false;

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
        if (runtime.shellMatchesHint("InputSettings.zoomEdit", key, modifiers)) {
            if (!autoRepeat)
                zoomStepper.beginEdit();
            return true;
        }
        if (runtime.shellMatchesHint("InputSettings.zoomIn", key, modifiers) || runtime.shellMatchesHint("InputSettings.zoomOut", key, modifiers) || runtime.shellMatchesHint("InputSettings.zoomReset", key, modifiers)) {
            if (!autoRepeat)
                (runtime.shellMatchesHint("InputSettings.zoomIn", key, modifiers) ? zoomStepper.increase() : runtime.shellMatchesHint("InputSettings.zoomOut", key, modifiers) ? zoomStepper.decrease() : zoomResetAction.trigger());
            return true;
        }
        for (const control of numericControls()) {
            if (runtime.shellMatchesHint(control.action, key, modifiers)) {
                if (!autoRepeat)
                    control.beginEdit();
                return true;
            }
        }
        for (const mapping of [
            {
                action: "InputSettings.acceleration",
                button: panel.value("accel_profile") === "flat" ? adaptiveChoice : flatChoice
            },
            {
                action: "InputSettings.naturalScroll",
                button: naturalScrollAction
            },
            {
                action: "InputSettings.tapToClick",
                button: tapToClickAction
            }
        ]) {
            if (runtime.shellMatchesHint(mapping.action, key, modifiers)) {
                if (!autoRepeat)
                    mapping.button.trigger();
                return true;
            }
        }
        return false;
    }

    Component {
        id: numericDelegate
        InputParameterControl {
            required property var modelData
            width: modelData.group === "touchpad" && panel.dualColumn ? (parent.width - panel.theme.spacing3) / 2 : parent.width
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            title: modelData.title
            action: modelData.action
            unit: modelData.unit || ""
            minimum: modelData.min
            maximum: modelData.max
            step: modelData.step
            value: panel.value(modelData.key)
            valueAvailable: panel.valueAvailable(modelData.key)
            resetAvailable: panel.overridden(modelData.key)
            busy: panel.busy
            onValueCommitted: next => panel.set(modelData.key, next)
            onResetRequested: panel.resetField(modelData.key)
            onEditEnded: panel.keyboardRequested()
        }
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
                panel.zoomAvailable = Number.isFinite(state.zoom);
                if (panel.zoomAvailable)
                    panel.zoom = state.zoom;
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
        title: "Screen magnification"
        actions: [
            ShellUtilityAction {
                id: zoomResetAction
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph("reset")
                title: "Reset magnification to 1×"
                shortcut: panel.runtime.shellHint("InputSettings.zoomReset")
                enabled: !panel.busy && panel.zoomAvailable && panel.zoom > 1
                onActivated: panel.run("zoom", ["1"])
            }
        ]
        Item {
            width: parent.width
            height: zoomStepper.implicitHeight
            ShellStepper {
                id: zoomStepper
                anchors.horizontalCenter: parent.horizontalCenter
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Zoom"
                enabled: panel.zoomAvailable && !panel.busy
                readback: panel.zoomAvailable ? panel.zoom.toFixed(2) + "×" : "Unavailable"
                readbackWidth: panel.theme.fontSize(100)
                decreaseShortcut: panel.runtime.shellHint("InputSettings.zoomOut")
                increaseShortcut: panel.runtime.shellHint("InputSettings.zoomIn")
                canDecrease: !panel.busy && panel.zoomAvailable && panel.zoom > 1
                canIncrease: !panel.busy && panel.zoomAvailable && panel.zoom < 4
                editable: panel.zoomAvailable && !panel.busy
                editShortcut: panel.runtime.shellHint("InputSettings.zoomEdit")
                numericValue: panel.zoom
                minimum: 1
                maximum: 4
                wholeNumber: false
                onDecreased: panel.magnify(-0.25)
                onIncreased: panel.magnify(0.25)
                onValueCommitted: next => panel.run("zoom", [String(next)])
                onEditEnded: panel.keyboardRequested()
            }
        }
        ShellText {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "Session-only · follows the pointer"
            textRole: ShellText.Supporting
            horizontalAlignment: Text.AlignHCenter
        }
    }

    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Input preferences"
        actions: [
            ShellUtilityAction {
                id: refreshAction
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph("refresh")
                title: "Refresh input devices"
                shortcut: panel.runtime.shellHint("InputSettings.refresh")
                enabled: !panel.busy
                onActivated: panel.refresh()
            },
            ShellUtilityAction {
                id: restoreAction
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph("reset")
                title: "Restore all input defaults"
                shortcut: panel.runtime.shellHint("InputSettings.defaults")
                enabled: !panel.busy && Object.keys(panel.overrides).length > 0
                onActivated: panel.run("reset")
            }
        ]
        ShellText {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: (panel.devices.mice || []).length + " pointers · " + (panel.devices.keyboards || []).length + " keyboards · " + (panel.devices.touchpads || []).length + " touchpads"
            textRole: ShellText.Supporting
        }
        Flow {
            width: parent.width
            spacing: panel.theme.spacing3

            ShellSection {
                width: panel.dualColumn ? (parent.width - parent.spacing) / 2 : parent.width
                runtime: panel.runtime
                theme: panel.theme
                title: "Pointer"
                Column {
                    width: parent.width
                    spacing: panel.theme.spacing3
                    Repeater {
                        id: pointerNumbers
                        model: panel.numericEntries.filter(entry => entry.group === "pointer")
                        delegate: numericDelegate
                    }
                    Column {
                        width: parent.width
                        spacing: panel.theme.spacing1
                        Row {
                            width: parent.width
                            spacing: panel.theme.spacing2
                            ShellText {
                                width: Math.max(1, parent.width - accelerationHint.width - accelerationReset.width - parent.spacing * 2)
                                anchors.verticalCenter: parent.verticalCenter
                                runtime: panel.runtime
                                theme: panel.theme
                                text: "Acceleration"
                                textRole: ShellText.Action
                            }
                            KeyHint {
                                id: accelerationHint
                                anchors.verticalCenter: parent.verticalCenter
                                runtime: panel.runtime
                                theme: panel.theme
                                shortcut: panel.runtime.shellHint("InputSettings.acceleration")
                                compact: true
                            }
                            ShellUtilityAction {
                                id: accelerationReset
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                icon: DesktopIcons.actionGlyph("reset")
                                title: "Restore acceleration default"
                                enabled: !panel.busy && panel.overridden("accel_profile")
                                onActivated: panel.resetField("accel_profile")
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: panel.theme.spacing1
                            ShellChoice {
                                id: flatChoice
                                width: (parent.width - parent.spacing) / 2
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: "Flat"
                                active: panel.value("accel_profile") === "flat"
                                enabled: !panel.busy && panel.valueAvailable("accel_profile")
                                onActivated: panel.set("accel_profile", "flat")
                            }
                            ShellChoice {
                                id: adaptiveChoice
                                width: (parent.width - parent.spacing) / 2
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: "Adaptive"
                                active: panel.value("accel_profile") === "adaptive"
                                enabled: !panel.busy && panel.valueAvailable("accel_profile")
                                onActivated: panel.set("accel_profile", "adaptive")
                            }
                        }
                    }
                }
            }

            ShellSection {
                width: panel.dualColumn ? (parent.width - parent.spacing) / 2 : parent.width
                runtime: panel.runtime
                theme: panel.theme
                title: "Keyboard"
                Column {
                    width: parent.width
                    spacing: panel.theme.spacing3
                    Repeater {
                        id: keyboardNumbers
                        model: panel.numericEntries.filter(entry => entry.group === "keyboard")
                        delegate: numericDelegate
                    }
                }
            }
        }

        ShellSection {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            title: "Touchpad & gestures"
            detail: panel.hasTouchpad ? (panel.devices.touchpads || []).length + " detected" : "No touchpad detected"
            Flow {
                visible: panel.hasTouchpad
                width: parent.width
                height: visible ? implicitHeight : 0
                spacing: panel.theme.spacing3
                Repeater {
                    id: touchpadNumbers
                    model: panel.hasTouchpad ? panel.numericEntries.filter(entry => entry.group === "touchpad") : []
                    delegate: numericDelegate
                }
            }
            Flow {
                visible: panel.hasTouchpad
                width: parent.width
                height: visible ? implicitHeight : 0
                spacing: panel.theme.spacing2
                Row {
                    spacing: panel.theme.spacing1
                    ShellAction {
                        id: naturalScrollAction
                        width: implicitWidth
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        switchControl: true
                        title: "Natural scrolling"
                        active: panel.value("natural_scroll") === true
                        shortcut: panel.runtime.shellHint("InputSettings.naturalScroll")
                        enabled: panel.hasTouchpad && !panel.busy && panel.valueAvailable("natural_scroll")
                        onActivated: panel.toggle("natural_scroll")
                    }
                    ShellUtilityAction {
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("reset")
                        title: "Restore natural scrolling default"
                        enabled: !panel.busy && panel.overridden("natural_scroll")
                        onActivated: panel.resetField("natural_scroll")
                    }
                }
                Row {
                    spacing: panel.theme.spacing1
                    ShellAction {
                        id: tapToClickAction
                        width: implicitWidth
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        switchControl: true
                        title: "Tap to click"
                        active: panel.value("tap_to_click") === true
                        shortcut: panel.runtime.shellHint("InputSettings.tapToClick")
                        enabled: panel.hasTouchpad && !panel.busy && panel.valueAvailable("tap_to_click")
                        onActivated: panel.toggle("tap_to_click")
                    }
                    ShellUtilityAction {
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("reset")
                        title: "Restore tap-to-click default"
                        enabled: !panel.busy && panel.overridden("tap_to_click")
                        onActivated: panel.resetField("tap_to_click")
                    }
                }
            }
            ShellText {
                visible: !panel.hasTouchpad
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                text: "Touchpad settings become available when Hyprland detects a connected touchpad."
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
        }

        ShellText {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: panel.busy ? (panel.operation === "status" ? "Reading compositor input state…" : "Applying native input setting…") : panel.feedback || "Changes apply immediately · individual overrides inherit the current Nix defaults when restored"
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
    }
}
