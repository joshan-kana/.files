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
    property var bounds: ({})
    property var zoomBounds: ({
            min: 1,
            max: 1
        })
    property var overrides: ({})
    property var devices: ({})
    property real zoom: 1
    property bool zoomAvailable: false
    property string feedback: ""
    property string operation: "status"
    property bool refreshPending: false
    property real pendingZoom: NaN
    property var pendingSet: null
    readonly property bool busy: worker.running
    readonly property bool foregroundBusy: busy && operation !== "status"
    readonly property bool hasTouchpad: (devices.touchpads || []).length > 0
    readonly property bool hasOverrides: Object.keys(overrides).length > 0
    readonly property bool touchpadOverrides: ["scroll_factor", "workspace_swipe_distance", "natural_scroll", "tap_to_click"].some(key => overridden(key))
    readonly property bool showTouchpad: hasTouchpad || touchpadOverrides
    readonly property bool canRefresh: !busy && !!runtime.inputSettings
    readonly property bool editing: zoomControl.editing || numericControls().some(control => control?.editing)
    readonly property real groupMinimumWidth: theme.fontSize(365)
    readonly property bool dualColumn: width >= groupMinimumWidth * 2 + theme.spacing3
    property string selectedAction: "InputSettings.zoomEdit"
    readonly property var helpBindings: [
        {
            key: runtime.shellHint("SettingsDetail.select"),
            action: "Select input slider",
            visible: selectableControls().length > 1
        },
        {
            key: runtime.shellHint("SettingsDetail.adjust"),
            action: "Adjust selected slider",
            visible: selectableControls().length > 0
        },
        {
            key: runtime.shellHint("SystemContent.legend.activate_confirm"),
            action: "Edit selected value",
            visible: selectableControls().length > 0
        },
        {
            key: runtime.shellHint("InputSettings.zoomReset"),
            action: "Restore 1× zoom",
            visible: zoomAvailable
        },
        {
            key: runtime.shellHint("InputSettings.defaults"),
            action: "Restore input defaults",
            visible: hasOverrides
        },
        {
            key: runtime.shellHint("InputSettings.refresh"),
            action: "Refresh input devices"
        }
    ].filter(entry => entry.visible !== false)
    readonly property var numericEntries: [
        {
            key: "sensitivity",
            title: "Sensitivity",
            description: "Pointer speed",
            action: "InputSettings.speed",
            group: "pointer",
            step: 0.05
        },
        {
            key: "repeat_rate",
            title: "Repeat rate",
            description: "Keys per second",
            action: "InputSettings.repeatRate",
            group: "keyboard",
            step: 1,
            unit: "Hz"
        },
        {
            key: "repeat_delay",
            title: "Repeat delay",
            description: "Delay before repeating",
            action: "InputSettings.repeatDelay",
            group: "keyboard",
            step: 1,
            unit: "ms"
        },
        {
            key: "scroll_factor",
            title: "Scroll speed",
            description: "Touchpad scrolling",
            action: "InputSettings.scrollFactor",
            group: "touchpad",
            step: 0.05
        },
        {
            key: "workspace_swipe_distance",
            title: "Workspace swipe distance",
            description: "Gesture travel",
            action: "InputSettings.gestureDistance",
            group: "touchpad",
            step: 1,
            unit: "px"
        }
    ]
    signal keyboardRequested
    signal revealSelection(real top, real bottom)

    width: parent.width
    spacing: theme.spacing3
    onEngagedChanged: {
        if (engaged)
            refresh();
        else {
            deviceRefresh.stop();
            refreshPending = false;
            pendingZoom = NaN;
            pendingSet = null;
            for (const control of [zoomControl, ...numericControls()]) {
                if (control)
                    control.keyboardTarget = NaN;
            }
        }
    }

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
    function requestZoom(next: real): void {
        if (!zoomAvailable || !Number.isFinite(next))
            return;
        if (busy) {
            pendingZoom = next;
            return;
        }
        if (next !== zoom)
            run("zoom", [String(next)]);
    }
    function refresh(): void {
        if (!engaged)
            return;
        if (busy || editing) {
            refreshPending = true;
            return;
        }
        run("status");
    }
    function finishEdit(): void {
        keyboardRequested();
        if (refreshPending)
            Qt.callLater(() => refresh());
    }
    function set(key: string, next: var): void {
        if (busy) {
            pendingSet = {
                key,
                value: next
            };
            return;
        }
        if (valueAvailable(key) && value(key) === next)
            return;
        run("set", [key, JSON.stringify(next)]);
    }
    function resetDefaults(): void {
        if (hasOverrides)
            run("reset");
    }
    function resetField(key: string): void {
        run("set", [key, "default"]);
    }
    function toggle(key: string): void {
        if (!valueAvailable(key))
            return;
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
    function selectableControls(): var {
        return [zoomControl, ...numericControls()].filter(control => control && control.visible && control.supported && control.valueAvailable);
    }
    function selectedControl(): var {
        const controls = selectableControls();
        return controls.find(control => control.action === selectedAction) || controls[0] || null;
    }
    function selectControl(delta: int): void {
        const controls = selectableControls();
        if (controls.length === 0)
            return;
        const current = controls.findIndex(control => control.action === selectedAction);
        // Navigation wraps just like the shared Settings parameter editor.
        const index = (current < 0 ? 0 : current + delta + controls.length) % controls.length;
        const control = controls[index];
        selectedAction = control.action;
        keyboardRequested();
        const top = control.mapToItem(panel, 0, 0).y;
        revealSelection(top, top + control.height);
    }
    function cancelNested(): bool {
        if (zoomControl.cancel())
            return true;
        for (const control of numericControls()) {
            if (control?.editing)
                return control.cancel();
        }
        return false;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (editing)
            return false;

        // Vertical motion selects the active slider; horizontal motion
        // adjusts its value immediately, including while keys repeat.
        if (runtime.shellNavigates("controls", "up", key, "all", modifiers) || runtime.shellNavigates("controls", "down", key, "all", modifiers)) {
            if (!autoRepeat)
                selectControl(runtime.shellNavigates("controls", "up", key, "all", modifiers) ? -1 : 1);
            return true;
        }
        if (runtime.shellNavigates("controls", "left", key, "all", modifiers) || runtime.shellNavigates("controls", "right", key, "all", modifiers)) {
            const control = selectedControl();
            if (control)
                control.adjust(runtime.shellNavigates("controls", "left", key, "all", modifiers) ? -control.step : control.step);
            return true;
        }
        if (key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter")) {
            if (!autoRepeat)
                selectedControl()?.beginEdit();
            return true;
        }

        if (runtime.shellMatchesHint("InputSettings.zoomEdit", key, modifiers)) {
            if (!autoRepeat)
                zoomControl.beginEdit();
            return true;
        }
        if (runtime.shellMatchesHint("InputSettings.zoomReset", key, modifiers)) {
            if (!autoRepeat)
                zoomControl.reset();
            return true;
        }
        for (const control of numericControls()) {
            if (runtime.shellMatchesHint(control.action, key, modifiers)) {
                if (!autoRepeat) {
                    selectedAction = control.action;
                    control.beginEdit();
                }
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
            description: modelData.description
            action: modelData.action
            unit: modelData.unit || ""
            minimum: panel.bounds[modelData.key]?.min ?? 0
            maximum: panel.bounds[modelData.key]?.max ?? 0
            step: modelData.step
            value: panel.value(modelData.key)
            valueAvailable: panel.valueAvailable(modelData.key) && !!panel.bounds[modelData.key]
            supported: modelData.group !== "touchpad" || panel.hasTouchpad
            resetAvailable: panel.overridden(modelData.key)
            queueKeyboardUpdates: true
            selectedParameter: panel.selectedAction === modelData.action
            adjustShortcut: selectedParameter ? panel.runtime.shellHint("SettingsDetail.adjust") : ""
            onSelectedRequested: panel.selectedAction = modelData.action
            busy: panel.busy
            onValueCommitted: next => panel.set(modelData.key, next)
            onResetRequested: panel.resetField(modelData.key)
            onEditEnded: panel.finishEdit()
        }
    }

    // Monitor input-device changes only while this view is exposed.
    Process {
        running: panel.engaged
        command: ["udevadm", "monitor", "--udev", "--subsystem-match=input"]
        stdout: SplitParser {
            onRead: line => {
                if (panel.engaged && line.startsWith("UDEV") && (line.includes(" add ") || line.includes(" remove ")))
                    deviceRefresh.restart();
            }
        }
    }
    Timer {
        id: deviceRefresh
        interval: 350
        onTriggered: panel.refresh()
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
            // Commit the latest keyboard target after native readback.
            // Autorepeated input must not issue overlapping shell commands.
            const pendingSet = panel.pendingSet;
            panel.pendingSet = null;
            if (Number.isFinite(panel.pendingZoom)) {
                const target = panel.pendingZoom;
                panel.pendingZoom = NaN;
                if (exitCode !== 0)
                    panel.feedback = errors.text.trim().slice(0, 160) || "Input operation failed";
                else
                    Qt.callLater(() => panel.requestZoom(target));
            }
            if (panel.refreshPending) {
                panel.refreshPending = false;
                Qt.callLater(() => panel.refresh());
            }
            if (exitCode !== 0) {
                panel.feedback = errors.text.trim().slice(0, 160) || "Input operation failed";
                for (const control of [zoomControl, ...panel.numericControls()]) {
                    if (control)
                        control.keyboardTarget = NaN;
                }
                return;
            }
            try {
                const state = JSON.parse(output.text);
                panel.values = state.values || {};
                panel.bounds = state.bounds || {};
                panel.zoomBounds = state.zoomBounds || {
                    min: 1,
                    max: 1
                };
                panel.overrides = state.overrides || {};
                panel.devices = state.devices || {};
                panel.zoomAvailable = Number.isFinite(state.zoom) && panel.zoomBounds.max > panel.zoomBounds.min;
                if (panel.zoomAvailable)
                    panel.zoom = state.zoom;
                panel.feedback = "";
                if (pendingSet !== null)
                    Qt.callLater(() => panel.set(pendingSet.key, pendingSet.value));
            } catch (_) {
                panel.feedback = "Invalid native input readback";
            }
        }
    }

    InputParameterControl {
        id: zoomControl
        selectedParameter: panel.selectedAction === action
        queueKeyboardUpdates: true
        onSelectedRequested: panel.selectedAction = action
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        motion: panel.motion
        title: "Zoom"
        description: "Session-only · screen magnification"
        action: "InputSettings.zoomEdit"
        adjustShortcut: panel.selectedAction === zoomControl.action ? panel.runtime.shellHint("SettingsDetail.adjust") : ""
        resetShortcut: panel.runtime.shellHint("InputSettings.zoomReset")
        resetTitle: "Restore 1× magnification"
        unit: "×"
        minimum: panel.zoomBounds.min
        maximum: panel.zoomBounds.max
        step: 0.25
        value: panel.zoom
        valueAvailable: panel.zoomAvailable
        resetAvailable: panel.zoomAvailable && panel.zoom > panel.zoomBounds.min
        busy: panel.busy && !zoomControl.dragging
        liveUpdates: true
        onValueCommitted: next => panel.requestZoom(next)
        onResetRequested: panel.requestZoom(panel.zoomBounds.min)
        onEditEnded: panel.finishEdit()
    }

    ShellText {
        width: parent.width
        visible: panel.busy || panel.feedback.length > 0
        runtime: panel.runtime
        theme: panel.theme
        text: panel.busy ? (panel.operation === "status" ? "Reading native input state…" : "Applying input setting…") : panel.feedback
        textRole: ShellText.Supporting
        color: panel.feedback.length > 0 ? panel.theme.warning : panel.theme.textMuted
    }

    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Input preferences"
        detail: (panel.devices.mice || []).length + " pointers · " + (panel.devices.keyboards || []).length + " keyboards · " + (panel.devices.touchpads || []).length + " touchpads"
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
                    ShellSurface {
                        width: parent.width
                        implicitHeight: accelerationContent.implicitHeight + panel.theme.spacing3 * 2
                        theme: panel.theme
                        motion: panel.motion
                        surfaceLayer: ShellSurface.Control
                        cornerRadius: panel.theme.radiusMedium
                        fillColor: panel.theme.expressiveSurfaceStrong
                        Column {
                            id: accelerationContent
                            anchors.centerIn: parent
                            width: parent.width - panel.theme.spacing3 * 2
                            spacing: panel.theme.spacing2
                            Column {
                                width: parent.width
                                spacing: panel.theme.spacing1
                                ShellText {
                                    width: parent.width
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    text: "Acceleration"
                                    textRole: ShellText.Action
                                }
                                ShellText {
                                    width: parent.width
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    text: "Pointer movement curve"
                                    textRole: ShellText.Supporting
                                }
                            }
                            Row {
                                width: parent.width
                                height: accelerationReset.implicitHeight
                                Item {
                                    width: Math.max(0, parent.width - accelerationReset.width)
                                    height: 1
                                }
                                ShellUtilityAction {
                                    id: accelerationReset
                                    width: Math.min(implicitWidth, parent.width)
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
                                    shortcut: panel.value("accel_profile") === "adaptive" ? panel.runtime.shellHint("InputSettings.acceleration") : ""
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
                                    shortcut: panel.value("accel_profile") === "flat" ? panel.runtime.shellHint("InputSettings.acceleration") : ""
                                    active: panel.value("accel_profile") === "adaptive"
                                    enabled: !panel.busy && panel.valueAvailable("accel_profile")
                                    onActivated: panel.set("accel_profile", "adaptive")
                                }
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
                visible: panel.showTouchpad
                width: parent.width
                height: visible ? implicitHeight : 0
                spacing: panel.theme.spacing3
                Repeater {
                    id: touchpadNumbers
                    model: panel.showTouchpad ? panel.numericEntries.filter(entry => entry.group === "touchpad") : []
                    delegate: numericDelegate
                }
            }
            Flow {
                visible: panel.showTouchpad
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
                text: panel.touchpadOverrides ? "Touchpad disconnected · saved overrides can still be restored" : "Touchpad settings become available when a touchpad is detected."
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
        }
    }
    KeyHintStrip {
        visible: panel.selectableControls().length > 0
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        hints: [
            {
                shortcut: panel.runtime.shellHint("SettingsDetail.select"),
                label: "Select slider"
            },
            {
                shortcut: panel.runtime.shellHint("SystemContent.legend.activate_confirm"),
                label: "Edit value"
            }
        ]
    }
}
