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
    readonly property bool canRefresh: !busy && !previewActive && !changed
    readonly property bool canOpenNative: canRefresh && runtime.displaySettings.length > 0
    signal refreshRequested
    signal nativeRequested
    signal keyboardRequested
    property var monitors: []
    property int outputIndex: 0
    property var profiles: []
    property bool autoEligible: false
    property int profileIndex: 0
    readonly property var profile: profiles[profileIndex] || null
    property ConfirmationState profileDeletion: ConfirmationState {
        id: profileDeleteConfirmation
    }
    readonly property string deletePending: profileDeletion.pending
    onProfileIndexChanged: profileDeletion.cancel()
    onProfilesChanged: profileDeletion.cancel()
    readonly property bool profileActionsAvailable: !busy && !previewActive && !changed
    readonly property bool canSaveProfile: profileActionsAvailable && monitors.length > 0 && monitors.every(entry => entry.editable)
    readonly property var output: monitors[outputIndex] || null
    readonly property var availableColorModes: output?.availableColorModes || []
    readonly property int configuredVrrMode: output?.configuredVrrMode ?? -1
    readonly property var previewVrrMode: output?.previewVrrMode ?? null
    readonly property int displayedVrrMode: previewVrrMode ?? configuredVrrMode
    readonly property bool vrrSupported: output?.vrrSupported === true
    readonly property bool vrrEnabled: displayedVrrMode > 0
    function toggleVrr(): void {
        if (!vrrSupported || !canRefresh || !output?.editable)
            return;
        // Fullscreen VRR is the conservative enable policy. Preserve the
        // native preview/rollback transaction for both switch directions.
        run("preview-vrr", [output.name, vrrEnabled ? "0" : "2"]);
    }
    property var externalBrightness: ({
            supported: false,
            output: "",
            reason: ""
        })
    property string externalBrightnessError: ""
    readonly property bool externalBrightnessBusy: ddcWorker.running
    readonly property int externalBrightnessStep: runtime.adjustmentSteps.brightnessPercent
    readonly property var colorActions: ({
            srgb: "DisplaySettings.colorSrgb",
            wide: "DisplaySettings.colorWide",
            hdr: "DisplaySettings.colorHdr"
        })
    property string mode: ""
    property real scaleValue: 1
    property int orientation: 0
    property int positionX: 0
    property int positionY: 0
    property double deadline: 0
    property double clockMs: Date.now()
    readonly property bool previewActive: deadline > 0
    property string error: ""
    property string activeCommand: ""
    readonly property bool foregroundBusy: busy && activeCommand !== "status"
    readonly property bool busy: worker.running
    readonly property bool editable: !!output?.editable && !busy && !previewActive
    readonly property var modes: output ? [...new Set([output.currentMode, ...(output.availableModes || []), mode].filter(value => !!value))] : []
    readonly property var resolutions: [...new Set(modes.map(value => value.split("@")[0]))]
    readonly property var refreshModes: modes.filter(value => value.split("@")[0] === mode.split("@")[0])
    readonly property var openSelector: resolutionSelector.expanded ? resolutionSelector : refreshSelector.expanded ? refreshSelector : profileSelector.expanded ? profileSelector : null
    function formatRate(value: string): string {
        const rate = Number.parseFloat(value.split("@")[1]);
        return Number.isFinite(rate) ? Number(rate.toFixed(2)) + " Hz" : value;
    }
    readonly property var scales: {
        const dimensions = mode.split("@")[0].split("x").map(Number);
        const candidates = [1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 3];
        if (output && mode === output.currentMode)
            candidates.push(output.scale);
        return [...new Set(candidates)].filter(scale => {
            if (output && mode === output.currentMode && scale === output.scale)
                return true;
            return dimensions.length === 2 && dimensions.every(size => size > 0 && Math.abs(size / scale - Math.round(size / scale)) < 0.001);
        }).sort((a, b) => a - b);
    }
    readonly property bool changed: !!output && (mode !== output.currentMode || scaleValue !== output.scale || orientation !== output.transform || positionX !== output.x || positionY !== output.y)
    readonly property var logicalOutputs: monitors.filter(entry => !entry.disabled).map(entry => {
        const staged = entry.name === output?.name;
        const dimensions = (staged ? mode : entry.currentMode).split("@")[0].split("x").map(Number);
        const scale = Math.max(0.01, staged ? scaleValue : entry.scale);
        const rotated = (staged ? orientation : entry.transform) % 2 === 1;
        const rawWidth = dimensions[0] || entry.width;
        const rawHeight = dimensions[1] || entry.height;
        return {
            name: entry.name,
            x: staged ? positionX : entry.x,
            y: staged ? positionY : entry.y,
            width: (rotated ? rawHeight : rawWidth) / scale,
            height: (rotated ? rawWidth : rawHeight) / scale,
            selected: staged
        };
    })
    readonly property real layoutLeft: Math.min(0, ...logicalOutputs.map(entry => entry.x))
    readonly property real layoutTop: Math.min(0, ...logicalOutputs.map(entry => entry.y))
    readonly property real layoutRight: Math.max(1, ...logicalOutputs.map(entry => entry.x + entry.width))
    readonly property real layoutBottom: Math.max(1, ...logicalOutputs.map(entry => entry.y + entry.height))
    spacing: theme.spacing2

    onEngagedChanged: {
        profileDeletion.cancel();
        if (engaged)
            refresh();
        else {
            resolutionSelector.cancel();
            refreshSelector.cancel();
            profileSelector.cancel();
            if (previewActive && !busy)
                run("rollback");
        }
    }

    Timer {
        interval: 250
        repeat: true
        running: panel.engaged && panel.previewActive
        onTriggered: {
            panel.clockMs = Date.now();
            if (panel.clockMs >= panel.deadline * 1000 && !panel.busy)
                panel.refresh();
        }
    }
    Process {
        id: worker
        stdout: StdioCollector {
            id: response
        }
        stderr: StdioCollector {
            id: errors
        }
        onExited: (code, status) => {
            if (code === 0) {
                try {
                    const data = JSON.parse(response.text);
                    const previous = panel.output?.name;
                    panel.monitors = data.monitors;
                    panel.profiles = data.profiles || [];
                    panel.autoEligible = data.autoEligible === true;
                    panel.profileIndex = Math.max(0, Math.min(panel.profileIndex, panel.profiles.length - 1));
                    const index = panel.monitors.findIndex(entry => entry.name === previous);
                    panel.outputIndex = index >= 0 ? index : 0;
                    panel.deadline = data.deadline;
                    panel.clockMs = Date.now();
                    panel.loadValues();
                    if (panel.engaged)
                        Qt.callLater(() => panel.refreshExternalBrightness());
                    if (!panel.engaged && panel.previewActive)
                        Qt.callLater(() => panel.run("rollback"));
                } catch (_) {
                    panel.error = "Invalid display state";
                }
            } else {
                panel.error = errors.text.trim() || "Display operation failed";
                if (panel.activeCommand !== "status")
                    Qt.callLater(() => panel.refresh());
            }
        }
    }
    Process {
        id: ddcWorker
        stdout: StdioCollector {
            id: ddcResponse
        }
        stderr: StdioCollector {
            id: ddcErrors
        }
        onExited: (code, status) => {
            if (code === 0) {
                try {
                    const data = JSON.parse(ddcResponse.text);
                    if (data.output === panel.output?.name) {
                        panel.externalBrightness = data;
                        panel.externalBrightnessError = "";
                    } else if (panel.engaged) {
                        Qt.callLater(() => panel.refreshExternalBrightness());
                    }
                } catch (_) {
                    panel.externalBrightnessError = "Invalid DDC/CI readback";
                }
            } else {
                panel.externalBrightnessError = ddcErrors.text.trim() || "External brightness adjustment was not confirmed";
            }
        }
    }
    function refreshExternalBrightness(): void {
        if (!engaged || !output || externalBrightnessBusy || !runtime.displayDdc)
            return;
        externalBrightnessError = "";
        ddcWorker.exec([runtime.displayDdc, "status", output.name]);
    }
    function changeExternalBrightness(value: real): void {
        if (!externalBrightness.supported || externalBrightness.output !== output?.name || externalBrightnessBusy)
            return;
        const percent = Math.round(value);
        if (percent < 0 || percent > 100)
            return;
        externalBrightnessError = "";
        ddcWorker.exec([runtime.displayDdc, "set", output.name, String(percent)]);
    }

    function run(action: string, args = []): void {
        if (busy || !runtime.displayControl)
            return;
        if (action !== "status")
            error = "";
        activeCommand = action;
        worker.exec([runtime.displayControl, action, ...args]);
    }
    function refresh(): void {
        run("status");
    }
    function loadValues(): void {
        if (!output)
            return;
        mode = output.currentMode;
        scaleValue = output.scale;
        orientation = output.transform;
        positionX = output.x;
        positionY = output.y;
    }
    function selectOutput(name: string): void {
        if (!canRefresh || monitors.length < 2)
            return;
        const index = monitors.findIndex(entry => entry.name === name);
        if (index < 0 || index === outputIndex)
            return;
        outputIndex = index;
        loadValues();
        externalBrightness = {
            supported: false,
            output: "",
            reason: ""
        };
        Qt.callLater(() => refreshExternalBrightness());
    }
    function cycleOutput(): void {
        if (!canRefresh || monitors.length < 2)
            return;
        selectOutput(monitors[(outputIndex + 1) % monitors.length].name);
    }
    function selectMode(value: string): void {
        if (!editable || !modes.includes(value))
            return;
        mode = value;
        if (!scales.includes(scaleValue))
            scaleValue = scales.reduce((best, entry) => Math.abs(entry - scaleValue) < Math.abs(best - scaleValue) ? entry : best, 1);
    }
    function selectResolution(index: int): void {
        const resolution = resolutions[index];
        const rate = Number.parseFloat(mode.split("@")[1]);
        const matching = modes.filter(value => value.split("@")[0] === resolution);
        if (matching.length)
            selectMode(matching.reduce((best, entry) => Math.abs(Number.parseFloat(entry.split("@")[1]) - rate) < Math.abs(Number.parseFloat(best.split("@")[1]) - rate) ? entry : best));
    }
    function scaleFits(value: real): bool {
        const dimensions = mode.split("@")[0].split("x").map(Number);
        return dimensions.length === 2 && dimensions.every(size => size > 0 && Math.abs(size / value - Math.round(size / value)) < 0.001);
    }
    function parseResolution(value: string): var {
        const match = String(value).trim().match(/^(\d+)\s*[x×]\s*(\d+)$/i);
        if (!match)
            return {
                valid: false,
                reason: "Enter width × height, such as 2560 × 1440"
            };
        const width = Number(match[1]);
        const height = Number(match[2]);
        if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) || width < 320 || width > 16384 || height < 200 || height > 8640)
            return {
                valid: false,
                reason: "Width 320–16384 px; height 200–8640 px"
            };
        return {
            valid: true,
            value: width + "x" + height
        };
    }
    function parseRefresh(value: string): var {
        const match = String(value).trim().match(/^(\d+(?:\.\d+)?)\s*(?:hz)?$/i);
        if (!match)
            return {
                valid: false,
                reason: "Enter a refresh rate, such as 59.94 Hz"
            };
        const rate = Number(match[1]);
        if (!Number.isFinite(rate) || rate < 20 || rate > 1000)
            return {
                valid: false,
                reason: "Refresh rate must be 20–1000 Hz"
            };
        return {
            valid: true,
            value: String(Number(rate.toFixed(3)))
        };
    }
    function stageScale(value: real): void {
        if (!editable)
            return;
        if (!scaleFits(value)) {
            error = "Scale must produce whole logical pixels at this resolution";
            return;
        }
        error = "";
        scaleValue = value;
    }
    function stageMode(width: int, height: int, rate: real): void {
        if (!editable)
            return;
        mode = width + "x" + height + "@" + Number(rate.toFixed(3));
        if (!scaleFits(scaleValue))
            scaleValue = 1;
        error = "";
    }
    function cycleScale(delta: int): void {
        if (!editable || scales.length === 0)
            return;
        const candidates = scales.filter(value => delta < 0 ? value < scaleValue : value > scaleValue);
        if (candidates.length)
            stageScale(delta < 0 ? candidates[candidates.length - 1] : candidates[0]);
    }
    function cycleOrientation(): void {
        (orientationChoices.itemAt((orientation + 1) % 4) as ShellAction)?.trigger();
    }
    function previewOrKeep(): void {
        if (previewActive) {
            run("keep");
        } else if (editable && changed) {
            run("preview", [output.name, mode, String(scaleValue), String(orientation), String(positionX), String(positionY)]);
        }
    }
    function requestDeleteProfile(): void {
        if (!profileActionsAvailable || !profile || openSelector || deletePending.length > 0)
            return;
        profileDeletion.request(String(profileIndex) + ":" + profile.label);
    }
    function confirmDeleteProfile(): void {
        if (!profile || !profileActionsAvailable || !profileDeletion.confirm(String(profileIndex) + ":" + profile.label))
            return;
        run("delete-profile", [String(profileIndex)]);
    }
    readonly property var exactFields: [positionXInput, positionYInput]
    readonly property bool textEditing: resolutionSelector.editing || refreshSelector.editing || scaleStepper.editing || externalBrightnessInput.editing || exactFields.some(field => field.editing)
    readonly property string nestedBackLabel: textEditing ? "Exit display field" : deletePending.length > 0 ? "Cancel display deletion" : openSelector ? "Close display selection" : previewActive ? "Roll back display preview" : changed ? "Discard display changes" : ""
    function cancelNested(): bool {
        if (resolutionSelector.editing)
            return resolutionSelector.cancel();
        if (refreshSelector.editing)
            return refreshSelector.cancel();
        if (scaleStepper.editing)
            return scaleStepper.cancelEdit();
        if (externalBrightnessInput.editing)
            return externalBrightnessInput.cancel();
        const editingField = exactFields.find(field => field.editing);
        if (editingField)
            return editingField.cancel();
        if (deletePending.length > 0) {
            profileDeletion.cancel();
            return true;
        }
        if (openSelector)
            return openSelector.cancel();
        if (previewActive) {
            run("rollback");
            return true;
        }
        if (changed) {
            loadValues();
            return true;
        }
        return busy;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (textEditing)
            return false;
        if (deletePending.length > 0) {
            if (!autoRepeat && runtime.shellMatchesHint("DisplaySettings.confirmDelete", key, modifiers))
                confirmDeleteProfile();
            else if (!autoRepeat && runtime.shellMatchesHint("DisplaySettings.cancelDelete", key, modifiers))
                profileDeletion.cancel();
            return true;
        }
        if (autoRepeat && key === runtime.shellKeyCode("controls", "Escape"))
            return true;
        if (runtime.shellMatchesHint("DisplaySettings.externalBrightnessEdit", key, modifiers)) {
            if (!autoRepeat && externalBrightness.supported)
                externalBrightnessInput.beginEdit();
            return true;
        }
        if (runtime.shellMatchesHint("DisplaySettings.externalBrightnessDown", key, modifiers) || runtime.shellMatchesHint("DisplaySettings.externalBrightnessUp", key, modifiers)) {
            if (!autoRepeat) {
                const decrease = runtime.shellMatchesHint("DisplaySettings.externalBrightnessDown", key, modifiers);
                (decrease ? externalBrightnessDown : externalBrightnessUp).trigger();
            }
            return true;
        }
        const exact = [["DisplaySettings.editResolution", resolutionSelector], ["DisplaySettings.editRefresh", refreshSelector], ["DisplaySettings.editScale", scaleStepper], ["DisplaySettings.editPositionX", positionXInput], ["DisplaySettings.editPositionY", positionYInput]].find(([id]) => runtime.shellMatchesHint(id, key, modifiers));
        if (exact) {
            if (!autoRepeat && editable) {
                if (exact[1] === resolutionSelector || exact[1] === refreshSelector)
                    exact[1].beginExactEdit();
                else if (exact[1].visible)
                    exact[1].beginEdit();
            }
            return true;
        }
        if (openSelector) {
            if (runtime.shellNavigates("controls", "up", key, "all", modifiers))
                openSelector.moveHighlight(-1);
            else if (runtime.shellNavigates("controls", "down", key, "all", modifiers))
                openSelector.moveHighlight(1);
            else if (runtime.shellMatchesHint("DisplaySettings.apply", key, modifiers) || (key === runtime.shellKeyCode("controls", "Enter") && modifiers === Qt.NoModifier)) {
                if (!autoRepeat)
                    openSelector.commit();
            } else if (runtime.shellMatchesHint("DisplaySettings.cancel", key, modifiers) || key === runtime.shellKeyCode("controls", "Escape")) {
                openSelector.cancel();
            } else if (!autoRepeat && runtime.shellMatchesHint("DisplaySettings.mode", key, modifiers)) {
                resolutionSelector.toggle();
            } else if (!autoRepeat && runtime.shellMatchesHint("DisplaySettings.refreshRate", key, modifiers)) {
                refreshSelector.toggle();
            } else if (!autoRepeat && runtime.shellMatchesHint("DisplaySettings.nextProfile", key, modifiers)) {
                profileSelector.toggle();
            }
            return true;
        }
        if (runtime.shellMatchesHint("DisplaySettings.vrrMode", key, modifiers)) {
            if (!autoRepeat)
                vrrSwitchAction.trigger();
            return true;
        }
        const requestedColor = availableColorModes.find(mode => runtime.shellMatchesHint(colorActions[mode], key, modifiers));
        if (requestedColor) {
            if (!autoRepeat)
                (colorChoices.itemAt(availableColorModes.indexOf(requestedColor)) as ShellAction)?.trigger();
            return true;
        }
        const actions = ["DisplaySettings.saveProfile", "DisplaySettings.nextProfile", "DisplaySettings.previewProfile", "DisplaySettings.deleteProfile", "DisplaySettings.apply", "DisplaySettings.cancel", "DisplaySettings.refresh", "DisplaySettings.native", "DisplaySettings.output", "DisplaySettings.mode", "DisplaySettings.refreshRate", "DisplaySettings.scale", "DisplaySettings.previousScale", "DisplaySettings.orientation", "DisplaySettings.moveLeft", "DisplaySettings.moveRight", "DisplaySettings.moveUp", "DisplaySettings.moveDown"];
        for (const id of actions) {
            const action = id.split(".")[1];
            if (!runtime.shellMatchesHint(id, key, modifiers) && !(action === "apply" && key === runtime.shellKeyCode("controls", "Enter") && modifiers === Qt.NoModifier))
                continue;
            if (autoRepeat && !action.startsWith("move"))
                return true;
            if (action === "saveProfile")
                saveProfileAction.trigger();
            else if (action === "nextProfile")
                profileSelector.toggle();
            else if (action === "previewProfile")
                loadProfileAction.trigger();
            else if (action === "deleteProfile")
                deleteProfileAction.trigger();
            else if (action === "apply")
                previewAction.trigger();
            else if (action === "cancel")
                cancelNested();
            else if (action === "refresh")
                refreshRequested();
            else if (action === "native")
                nativeRequested();
            else if (action === "output")
                cycleOutput();
            else if (action === "mode")
                resolutionSelector.toggle();
            else if (action === "refreshRate")
                refreshSelector.toggle();
            else if (action === "scale")
                scaleStepper.increase();
            else if (action === "previousScale")
                scaleStepper.decrease();
            else if (action === "orientation")
                cycleOrientation();
            else if (editable && monitors.length > 1) {
                if (action === "moveLeft")
                    positionX = Math.max(-32768, positionX - 100);
                else if (action === "moveRight")
                    positionX = Math.min(32768, positionX + 100);
                else if (action === "moveUp")
                    positionY = Math.max(-32768, positionY - 100);
                else if (action === "moveDown")
                    positionY = Math.min(32768, positionY + 100);
            }
            return true;
        }
        return false;
    }

    ShellText {
        visible: text.length > 0
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        text: panel.error || (panel.previewActive ? "Keep the new layout within " + Math.max(0, Math.ceil(panel.deadline - panel.clockMs / 1000)) + " seconds; otherwise it reverts." : panel.busy ? "Reading compositor state…" : panel.output ? "" : "No outputs reported")
        color: panel.error || panel.previewActive ? panel.theme.warning : panel.theme.textMuted
        wrapMode: Text.WordWrap
    }
    ShellAction {
        visible: panel.monitors.length > 1
        width: parent.width
        height: implicitHeight
        runtime: panel.runtime
        theme: panel.theme
        motion: panel.motion
        compact: true
        horizontalCompact: true
        title: panel.output ? panel.output.name + " · " + (panel.outputIndex + 1) + "/" + panel.monitors.length : "No display"
        shortcut: panel.runtime.shellHint("DisplaySettings.output")
        enabled: panel.canRefresh && panel.monitors.length > 1
        onActivated: panel.cycleOutput()
    }
    ShellText {
        visible: panel.monitors.length === 1 && !!panel.output
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        text: panel.output ? panel.output.name + " · connected output" : ""
        textRole: ShellText.Supporting
    }
    ShellSurface {
        visible: panel.monitors.length > 1
        width: parent.width
        height: visible ? panel.theme.fontSize(150) : 0
        theme: panel.theme
        motion: panel.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: panel.theme.radiusMedium
        Item {
            id: displayMap
            anchors.fill: parent
            anchors.margins: panel.theme.spacing3
            readonly property real mapScale: Math.min(width / Math.max(1, panel.layoutRight - panel.layoutLeft), height / Math.max(1, panel.layoutBottom - panel.layoutTop))
            readonly property real offsetX: (width - (panel.layoutRight - panel.layoutLeft) * mapScale) / 2
            readonly property real offsetY: (height - (panel.layoutBottom - panel.layoutTop) * mapScale) / 2
            Repeater {
                model: panel.logicalOutputs
                delegate: ShellSurface {
                    id: outputShape
                    required property var modelData
                    x: displayMap.offsetX + (modelData.x - panel.layoutLeft) * displayMap.mapScale
                    y: displayMap.offsetY + (modelData.y - panel.layoutTop) * displayMap.mapScale
                    width: Math.max(2, modelData.width * displayMap.mapScale - 2)
                    height: Math.max(2, modelData.height * displayMap.mapScale - 2)
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: Math.min(panel.theme.radiusSmall, Math.min(width, height) / 6)
                    outlined: modelData.selected
                    borderColor: modelData.selected ? panel.theme.focusColor : panel.theme.subtleBorder
                    borderWidth: modelData.selected ? panel.theme.borderFocus : panel.theme.borderThin
                    fillColor: modelData.selected ? panel.theme.choiceFill(panel.theme.choiceColor) : panel.theme.controlBase
                    Accessible.role: panel.monitors.length > 1 ? Accessible.Grouping : Accessible.StaticText
                    Accessible.name: modelData.name + (modelData.selected ? ", selected" : "") + ", " + Math.round(modelData.width) + " by " + Math.round(modelData.height) + " logical pixels"
                    ShellText {
                        anchors.centerIn: parent
                        width: parent.width - panel.theme.spacing2
                        visible: width > panel.theme.fontSize(45) && parent.height > implicitHeight
                        horizontalAlignment: Text.AlignHCenter
                        runtime: panel.runtime
                        theme: panel.theme
                        text: outputShape.modelData.name
                        textRole: ShellText.Action
                        elide: Text.ElideRight
                    }
                    StateLayer {
                        visible: panel.monitors.length > 1
                        theme: panel.theme
                        motion: panel.motion
                        selected: outputShape.modelData.selected
                        disabled: !panel.canRefresh
                        stateColor: panel.theme.choiceColor
                        cornerRadius: outputShape.cornerRadius
                        Accessible.role: Accessible.Button
                        Accessible.name: "Select " + outputShape.modelData.name + " display"
                        Accessible.onPressAction: panel.selectOutput(outputShape.modelData.name)
                        onActivated: panel.selectOutput(outputShape.modelData.name)
                    }
                }
            }
        }
    }
    ShellText {
        visible: !!panel.output && !panel.output.editable
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        text: "This layout cannot be saved here. Use the display editor."
        color: panel.theme.textMuted
        wrapMode: Text.WordWrap
    }
    ShellSection {
        visible: !!panel.output
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Display mode"
        detail: "Resolution · refresh rate · adaptive sync"
        Flow {
            id: displayParameters
            width: parent.width
            spacing: panel.theme.spacing2
            readonly property int columns: width >= panel.theme.fontSize(560) ? 2 : 1
            readonly property real fieldWidth: Math.floor((width - spacing * (columns - 1)) / columns)
            ShellSurface {
                id: resolutionCell
                width: displayParameters.fieldWidth
                height: Math.max(resolutionCellContent.implicitHeight, refreshCellContent.implicitHeight) + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Column {
                    id: resolutionCellContent
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing1
                    ShellValueSelector {
                        id: resolutionSelector
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "Resolution"
                        shortcut: panel.runtime.shellHint("DisplaySettings.mode")
                        confirmShortcut: panel.runtime.shellHint("DisplaySettings.apply")
                        options: panel.resolutions.map(value => value.replace("x", " × "))
                        selectedIndex: panel.resolutions.indexOf(panel.mode.split("@")[0])
                        exactEditable: true
                        editShortcut: panel.runtime.shellHint("DisplaySettings.editResolution")
                        exactText: panel.mode.split("@")[0].replace("x", " × ")
                        editText: panel.mode.split("@")[0]
                        validateExact: text => panel.parseResolution(text)
                        enabled: panel.editable
                        onExactCommitted: resolution => panel.stageMode(Number(resolution.split("x")[0]), Number(resolution.split("x")[1]), Number(panel.mode.split("@")[1]))
                        onEditEnded: panel.keyboardRequested()
                        onOpened: {
                            refreshSelector.cancel();
                            profileSelector.cancel();
                        }
                        onChosen: index => panel.selectResolution(index)
                    }
                }
            }
            ShellSurface {
                id: refreshCell
                width: displayParameters.fieldWidth
                height: Math.max(resolutionCellContent.implicitHeight, refreshCellContent.implicitHeight) + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Column {
                    id: refreshCellContent
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing1
                    Row {
                        width: parent.width
                        spacing: panel.theme.spacing2
                        ShellValueSelector {
                            id: refreshSelector
                            width: Math.max(1, parent.width - vrrColumn.width - parent.spacing)
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: "Refresh rate"
                            shortcut: panel.runtime.shellHint("DisplaySettings.refreshRate")
                            confirmShortcut: panel.runtime.shellHint("DisplaySettings.apply")
                            options: panel.refreshModes.map(value => panel.formatRate(value))
                            selectedIndex: panel.refreshModes.indexOf(panel.mode)
                            exactEditable: true
                            editShortcut: panel.runtime.shellHint("DisplaySettings.editRefresh")
                            exactText: panel.formatRate(panel.mode)
                            editText: panel.mode.split("@")[1] || ""
                            validateExact: text => panel.parseRefresh(text)
                            enabled: panel.editable
                            onExactCommitted: rate => panel.stageMode(Number(panel.mode.split("@")[0].split("x")[0]), Number(panel.mode.split("@")[0].split("x")[1]), Number(rate))
                            onEditEnded: panel.keyboardRequested()
                            onOpened: {
                                resolutionSelector.cancel();
                                profileSelector.cancel();
                            }
                            onChosen: index => panel.selectMode(panel.refreshModes[index])
                        }
                        Column {
                            id: vrrColumn
                            width: Math.min(panel.theme.fontSize(170), Math.max(panel.theme.fontSize(120), parent.width * 0.32))
                            spacing: panel.theme.spacing1
                            ShellText {
                                width: parent.width
                                runtime: panel.runtime
                                theme: panel.theme
                                text: "Adaptive sync"
                                textRole: ShellText.Supporting
                            }
                            ShellAction {
                                id: vrrSwitchAction
                                width: parent.width
                                height: Math.max(panel.theme.minActionTarget, refreshSelector.controlHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                switchControl: true
                                title: "VRR"
                                subtitle: !panel.vrrSupported ? "Unavailable on this display" : panel.previewVrrMode !== null ? "Previewing variable refresh rate" : panel.displayedVrrMode < 0 ? "Using global VRR policy" : panel.vrrEnabled ? "Variable refresh rate enabled" : "Variable refresh rate disabled"
                                active: panel.vrrEnabled
                                shortcut: panel.runtime.shellHint("DisplaySettings.vrrMode")
                                enabled: panel.vrrSupported && panel.canRefresh && !!panel.output?.editable
                                onActivated: panel.toggleVrr()
                            }
                        }
                    }
                }
            }
        }
    }
    ShellSection {
        visible: !!panel.output
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Layout and orientation"
        detail: "Logical scaling and output rotation"
        Flow {
            id: layoutParameters
            width: parent.width
            spacing: panel.theme.spacing2
            readonly property int columns: width >= panel.theme.fontSize(560) ? 2 : 1
            readonly property real fieldWidth: Math.floor((width - spacing * (columns - 1)) / columns)
            ShellSurface {
                id: scaleCell
                width: layoutParameters.fieldWidth
                height: Math.max(scaleCellContent.implicitHeight, orientationCellContent.implicitHeight) + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Column {
                    id: scaleCellContent
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing1
                    ShellStepper {
                        id: scaleStepper
                        width: parent.width
                        fillAvailableWidth: true
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "Scale"
                        readback: Math.round(panel.scaleValue * 100) + "%"
                        decreaseShortcut: panel.runtime.shellHint("DisplaySettings.previousScale")
                        increaseShortcut: panel.runtime.shellHint("DisplaySettings.scale")
                        canDecrease: panel.editable && panel.scales.some(value => value < panel.scaleValue)
                        canIncrease: panel.editable && panel.scales.some(value => value > panel.scaleValue)
                        onDecreased: panel.cycleScale(-1)
                        onIncreased: panel.cycleScale(1)
                        editable: panel.editable
                        editShortcut: panel.runtime.shellHint("DisplaySettings.editScale")
                        numericValue: panel.scaleValue * 100
                        minimum: 75
                        maximum: 300
                        wholeNumber: false
                        onValueCommitted: percent => panel.stageScale(percent / 100)
                        onEditEnded: panel.keyboardRequested()
                    }
                }
            }
            ShellSurface {
                id: orientationCell
                width: layoutParameters.fieldWidth
                height: Math.max(scaleCellContent.implicitHeight, orientationCellContent.implicitHeight) + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Flow {
                    id: orientationCellContent
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing1
                    readonly property bool oneLine: width >= orientationHint.implicitWidth + panel.theme.minActionTarget * 4 + spacing * 4
                    KeyHint {
                        id: orientationHint
                        width: implicitWidth
                        height: panel.theme.minActionTarget
                        runtime: panel.runtime
                        theme: panel.theme
                        shortcut: panel.runtime.shellHint("DisplaySettings.orientation")
                        label: "Orientation"
                        compact: true
                    }
                    Row {
                        id: orientationRow
                        width: orientationCellContent.oneLine ? Math.max(1, orientationCellContent.width - orientationHint.width - orientationCellContent.spacing) : orientationCellContent.width
                        height: scaleStepper.stacked ? scaleStepper.buttonHeight : scaleStepper.height
                        spacing: Math.max(2, panel.theme.spacing1 / 2)
                        Repeater {
                            id: orientationChoices
                            model: ["0°", "90°", "180°", "270°"]
                            delegate: ShellChoice {
                                required property int index
                                required property string modelData
                                width: (orientationRow.width - 3 * orientationRow.spacing) / 4
                                height: orientationRow.height
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: modelData
                                icon: DesktopIcons.glyphFor("displays")
                                iconRotation: index * 90
                                choices: orientationChoices
                                choiceIndex: index
                                active: panel.orientation === index
                                enabled: panel.editable
                                Accessible.name: "Orientation " + modelData
                                onActivated: panel.orientation = index
                            }
                        }
                    }
                }
            }
        }
        Row {
            visible: panel.monitors.length > 1
            width: parent.width
            height: visible ? 40 : 0
            spacing: panel.theme.spacing2
            Repeater {
                model: [
                    {
                        key: "moveLeft",
                        action: "DisplaySettings.moveLeft",
                        title: "← 100"
                    },
                    {
                        key: "moveDown",
                        action: "DisplaySettings.moveDown",
                        title: "↓ 100"
                    },
                    {
                        key: "moveUp",
                        action: "DisplaySettings.moveUp",
                        title: "↑ 100"
                    },
                    {
                        key: "moveRight",
                        action: "DisplaySettings.moveRight",
                        title: "→ 100"
                    }
                ]
                delegate: ShellAction {
                    id: moveAction
                    required property var modelData
                    width: (panel.width - 3 * panel.theme.spacing2) / 4
                    height: 40
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    title: moveAction.modelData.title
                    icon: ({
                            moveLeft: "󰁍",
                            moveDown: "󰁅",
                            moveUp: "󰁝",
                            moveRight: "󰁔"
                        })[moveAction.modelData.key] || ""
                    readback: panel.theme.showActionNames ? "" : "100"
                    shortcut: panel.runtime.shellHint(moveAction.modelData.action)
                    enabled: panel.editable && panel.monitors.length > 1
                    onActivated: {
                        if (moveAction.modelData.key === "moveLeft")
                            panel.positionX = Math.max(-32768, panel.positionX - 100);
                        else if (moveAction.modelData.key === "moveRight")
                            panel.positionX = Math.min(32768, panel.positionX + 100);
                        else if (moveAction.modelData.key === "moveUp")
                            panel.positionY = Math.max(-32768, panel.positionY - 100);
                        else
                            panel.positionY = Math.min(32768, panel.positionY + 100);
                    }
                }
            }
        }
        Row {
            visible: panel.monitors.length > 1
            width: parent.width
            height: visible ? implicitHeight : 0
            spacing: panel.theme.spacing2
            ShellNumericInput {
                id: positionXInput
                width: (parent.width - parent.spacing) / 2
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Exact horizontal position"
                editShortcut: panel.runtime.shellHint("DisplaySettings.editPositionX")
                showEditHint: true
                unit: "px"
                value: panel.positionX
                minimum: -32768
                maximum: 32768
                enabled: panel.editable
                onValueCommitted: value => panel.positionX = value
                onEditEnded: panel.keyboardRequested()
            }
            ShellNumericInput {
                id: positionYInput
                width: (parent.width - parent.spacing) / 2
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Exact vertical position"
                editShortcut: panel.runtime.shellHint("DisplaySettings.editPositionY")
                showEditHint: true
                unit: "px"
                value: panel.positionY
                minimum: -32768
                maximum: 32768
                enabled: panel.editable
                onValueCommitted: value => panel.positionY = value
                onEditEnded: panel.keyboardRequested()
            }
        }
    }

    ShellSection {
        visible: !!panel.output && panel.availableColorModes.length > 0
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Output color mode"
        detail: "Native compositor color management · preview with automatic rollback"
        Row {
            width: parent.width
            spacing: panel.theme.spacing2
            Repeater {
                id: colorChoices
                model: panel.availableColorModes
                delegate: ShellChoice {
                    required property int index
                    required property string modelData
                    width: (parent.width - (colorChoices.count - 1) * panel.theme.spacing2) / Math.max(1, colorChoices.count)
                    height: Math.max(panel.theme.minActionTarget, implicitHeight)
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    choices: colorChoices
                    choiceIndex: index
                    title: modelData === "srgb" ? "sRGB" : modelData === "hdr" ? "HDR" : "Wide gamut"
                    shortcut: panel.runtime.shellHint(panel.colorActions[modelData])
                    active: panel.output?.colorManagementPreset === modelData
                    enabled: panel.canRefresh && !!panel.output?.editable
                    onActivated: {
                        if (!active)
                            panel.run("preview-color", [panel.output.name, modelData]);
                    }
                }
            }
        }
        ShellText {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: panel.availableColorModes.length === 1 ? "Wide gamut and HDR unavailable on this output" : "Use the native editor for advanced profiles and calibration"
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
        ShellText {
            visible: !!panel.output?.iccProfile
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: panel.output?.iccProfile ? "Native ICC profile · " + panel.output.iccProfile : ""
            textRole: ShellText.Supporting
            wrapMode: Text.WrapAnywhere
        }
    }

    ShellSection {
        visible: !!panel.output
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "External monitor brightness"
        detail: "DDC/CI hardware brightness · available when the monitor can be identified"
        ShellText {
            visible: !panel.externalBrightness.supported || panel.externalBrightnessError.length > 0
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: panel.externalBrightnessError || panel.externalBrightness.reason || "Checking external hardware…"
            textRole: ShellText.Supporting
            color: panel.externalBrightnessError ? panel.theme.warning : panel.theme.textMuted
            wrapMode: Text.WordWrap
        }
        Column {
            visible: panel.externalBrightness.supported
            width: parent.width
            spacing: panel.theme.spacing1
            ShellText {
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                text: "Hardware brightness"
                textRole: ShellText.Supporting
            }
            Row {
                width: parent.width
                spacing: panel.theme.spacing2
                height: Math.max(externalBrightnessDown.implicitHeight, externalBrightnessInput.implicitHeight, externalBrightnessUp.implicitHeight)
                ShellAction {
                    id: externalBrightnessDown
                    width: Math.max(115, implicitWidth)
                    height: Math.max(panel.theme.minActionTarget, implicitHeight)
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    title: "−" + panel.externalBrightnessStep + "%"
                    icon: DesktopIcons.actionGlyph("decrease")
                    readback: panel.theme.showActionNames ? "" : panel.externalBrightnessStep + "%"
                    shortcut: panel.runtime.shellHint("DisplaySettings.externalBrightnessDown")
                    enabled: panel.externalBrightness.supported && !panel.externalBrightnessBusy && panel.externalBrightness.percent > 0
                    onActivated: panel.changeExternalBrightness(Math.max(0, panel.externalBrightness.percent - panel.externalBrightnessStep))
                }
                ShellNumericInput {
                    id: externalBrightnessInput
                    width: Math.max(1, parent.width - externalBrightnessDown.width - externalBrightnessUp.width - parent.spacing * 2)
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    title: "Hardware brightness"
                    inlineReadback: true
                    inlineFilled: true
                    inlineMinimumHeight: panel.theme.minActionTarget
                    unit: "%"
                    value: panel.externalBrightness.percent || 0
                    minimum: 0
                    maximum: 100
                    editShortcut: panel.runtime.shellHint("DisplaySettings.externalBrightnessEdit")
                    enabled: panel.externalBrightness.supported && !panel.externalBrightnessBusy
                    onValueCommitted: next => panel.changeExternalBrightness(next)
                    onEditEnded: panel.keyboardRequested()
                }
                ShellAction {
                    id: externalBrightnessUp
                    width: Math.max(115, implicitWidth)
                    height: Math.max(panel.theme.minActionTarget, implicitHeight)
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    title: "+" + panel.externalBrightnessStep + "%"
                    icon: DesktopIcons.actionGlyph("increase")
                    readback: panel.theme.showActionNames ? "" : panel.externalBrightnessStep + "%"
                    shortcut: panel.runtime.shellHint("DisplaySettings.externalBrightnessUp")
                    enabled: panel.externalBrightness.supported && !panel.externalBrightnessBusy && panel.externalBrightness.percent < 100
                    onActivated: panel.changeExternalBrightness(Math.min(100, panel.externalBrightness.percent + panel.externalBrightnessStep))
                }
            }
        }
    }

    ShellSection {
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        title: "Saved layouts"
        ShellText {
            visible: panel.autoEligible
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "Unique hardware match · saved layout restores automatically when displays reconnect"
            textRole: ShellText.Supporting
            color: panel.theme.positive
            wrapMode: Text.WordWrap
        }
        ShellText {
            visible: panel.profiles.length === 0
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "No saved layouts"
            textRole: ShellText.Supporting
        }
        ShellText {
            visible: panel.profiles.length > 0
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "Layout"
            textRole: ShellText.Supporting
        }
        Flow {
            id: savedLayoutControls
            width: parent.width
            height: childrenRect.height
            spacing: panel.theme.spacing2
            readonly property real minSelectorWidth: panel.theme.fontSize(140)
            readonly property real actionWidth: saveProfileAction.implicitWidth + (panel.profiles.length > 0 ? loadProfileAction.implicitWidth + deleteProfileAction.implicitWidth + spacing * 2 : 0)
            readonly property bool singleRow: panel.profiles.length > 0 && width >= actionWidth + minSelectorWidth + spacing
            ShellValueSelector {
                id: profileSelector
                visible: panel.profiles.length > 0
                width: visible ? (savedLayoutControls.singleRow ? Math.max(1, savedLayoutControls.width - savedLayoutControls.actionWidth - savedLayoutControls.spacing) : savedLayoutControls.width) : 0
                height: visible ? implicitHeight : 0
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Layout"
                showTitle: false
                shortcut: panel.runtime.shellHint("DisplaySettings.nextProfile")
                confirmShortcut: panel.runtime.shellHint("DisplaySettings.apply")
                options: panel.profiles.map(entry => entry.label + (entry.compatible ? "" : " · Different displays"))
                selectedIndex: panel.profileIndex
                enabled: panel.profileActionsAvailable && panel.profiles.length > 0 && panel.deletePending.length === 0
                onOpened: {
                    resolutionSelector.cancel();
                    refreshSelector.cancel();
                }
                onChosen: index => panel.profileIndex = index
            }
            Item {
                width: savedLayoutControls.singleRow ? savedLayoutControls.actionWidth : savedLayoutControls.width
                height: profileActions.height
                Flow {
                    id: profileActions
                    anchors.right: parent.right
                    width: Math.min(parent.width, savedLayoutControls.actionWidth)
                    height: childrenRect.height
                    spacing: savedLayoutControls.spacing
                    ShellUtilityAction {
                        id: saveProfileAction
                        height: panel.profiles.length > 0 ? profileSelector.controlHeight : implicitHeight
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("save")
                        title: "Save current layout"
                        shortcut: panel.runtime.shellHint("DisplaySettings.saveProfile")
                        enabled: panel.canSaveProfile
                        onActivated: panel.run("save-profile")
                    }
                    ShellUtilityAction {
                        id: loadProfileAction
                        visible: panel.profiles.length > 0
                        height: visible ? profileSelector.controlHeight : 0
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("confirm")
                        title: "Preview saved layout"
                        shortcut: panel.runtime.shellHint("DisplaySettings.previewProfile")
                        enabled: panel.profileActionsAvailable && !!panel.profile?.compatible && !profileSelector.expanded
                        onActivated: panel.run("preview-profile", [String(panel.profileIndex)])
                    }
                    ShellUtilityAction {
                        id: deleteProfileAction
                        visible: panel.profiles.length > 0
                        height: visible ? profileSelector.controlHeight : 0
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        icon: DesktopIcons.actionGlyph("delete")
                        title: "Remove selected layout"
                        activeColor: panel.theme.critical
                        shortcut: panel.runtime.shellHint("DisplaySettings.deleteProfile")
                        enabled: panel.profileActionsAvailable && !!panel.profile && !profileSelector.expanded && panel.deletePending.length === 0
                        onActivated: panel.requestDeleteProfile()
                    }
                }
            }
        }
        ShellText {
            visible: panel.deletePending.length > 0
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            text: "Remove " + (panel.profile?.label || "layout") + "? Confirm with " + panel.runtime.shellHint("DisplaySettings.confirmDelete") + " or cancel with " + panel.runtime.shellHint("DisplaySettings.cancelDelete")
            textRole: ShellText.Supporting
            color: panel.theme.warning
            wrapMode: Text.WordWrap
        }
        Row {
            visible: panel.deletePending.length > 0
            spacing: panel.theme.spacing2
            ShellAction {
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: "Confirm removal"
                icon: DesktopIcons.actionGlyph("confirm")
                actionId: "DisplaySettings.confirmDelete"
                onActivated: panel.confirmDeleteProfile()
            }
            ShellAction {
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: "Cancel"
                icon: DesktopIcons.actionGlyph("cancel")
                actionId: "DisplaySettings.cancelDelete"
                onActivated: panel.profileDeletion.cancel()
            }
        }
    }
    Row {
        width: parent.width
        height: Math.max(transactionStatus.implicitHeight, previewAction.implicitHeight, discardAction.implicitHeight)
        spacing: panel.theme.spacing2
        ShellText {
            id: transactionStatus
            width: Math.max(1, parent.width - previewAction.width - discardAction.width - parent.spacing * 2)
            anchors.verticalCenter: parent.verticalCenter
            runtime: panel.runtime
            theme: panel.theme
            text: panel.previewActive ? "Confirm temporary display change" : panel.changed ? "Unapplied display changes" : "Current display state"
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
        ShellAction {
            id: discardAction
            width: implicitWidth
            height: implicitHeight
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            compact: true
            horizontalCompact: true
            quietAction: true
            icon: DesktopIcons.actionGlyph("cancel")
            title: panel.previewActive ? "Revert" : "Discard"
            activeColor: panel.theme.warning
            shortcut: panel.runtime.shellHint("DisplaySettings.cancel")
            enabled: !panel.busy && (panel.previewActive || panel.changed)
            onActivated: panel.cancelNested()
        }
        ShellAction {
            id: previewAction
            width: implicitWidth
            height: implicitHeight
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            compact: true
            horizontalCompact: true
            icon: panel.previewActive ? DesktopIcons.actionGlyph("confirm") : "󰈈"
            title: panel.previewActive ? "Keep change" : "Preview layout"
            activeColor: panel.previewActive ? panel.theme.positive : panel.theme.commandColor
            shortcut: panel.runtime.shellHint("DisplaySettings.apply")
            prominentAction: enabled
            restingRadius: height / 2
            enabled: !panel.busy && (panel.previewActive || panel.editable && panel.changed)
            onActivated: panel.previewOrKeep()
        }
    }
}
