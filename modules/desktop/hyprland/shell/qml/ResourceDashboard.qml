pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons
import "NumericValue.js" as NumericValue

Item {
    id: panel
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property ResourceState resourceState

    readonly property var helpBindings: [
        {
            key: runtime.shellHint("ResourceDashboard.disk"),
            action: "Choose storage filesystem"
        },
        {
            key: runtime.shellHint("SystemContent.legend.switch_between_sampled_resource_history_and_per_core_cpu_activity"),
            action: "Switch between sampled resource history and per-core CPU activity"
        },
        {
            key: runtime.shellHint("SystemContent.legend.refresh_now"),
            action: "Refresh now"
        }
    ]

    property bool open: false
    property bool showCores: false
    property bool showProcesses: false
    readonly property bool animatesContentHeight: showCores || showProcesses || detailsProgress > 0.001
    property real detailsProgress: showCores || showProcesses ? 1 : 0
    property real coreReveal: showCores ? 1 : 0
    property real processReveal: showProcesses ? 1 : 0
    onProcessRevealChanged: if (!showProcesses && processReveal <= 0.001) {
        clearProcessSelection();
        resourceState.processes = [];
    }
    Behavior on coreReveal {
        NumberAnimation {
            duration: panel.motion.morph
            easing.type: panel.motion.morphType
            easing.bezierCurve: panel.motion.morphCurve
        }
    }
    Behavior on processReveal {
        NumberAnimation {
            duration: panel.motion.morph
            easing.type: panel.motion.morphType
            easing.bezierCurve: panel.motion.morphCurve
        }
    }
    Behavior on detailsProgress {
        NumberAnimation {
            duration: panel.motion.morph
            easing.type: panel.motion.morphType
            easing.bezierCurve: panel.motion.morphCurve
        }
    }
    property bool healthOpen: false
    property var driveHealth: []
    property string healthStatus: ""
    property StdioCollector healthOutput: StdioCollector {}
    property StdioCollector healthError: StdioCollector {}
    property Process healthProbe: Process {
        stdout: panel.healthOutput
        stderr: panel.healthError
        onExited: (code, status) => {
            if (!panel.open || !panel.healthOpen)
                return;
            try {
                const result = code === 0 ? JSON.parse(panel.healthOutput.text) : null;
                panel.driveHealth = result && Array.isArray(result.drives) ? result.drives : [];
                panel.healthStatus = result?.available ? (panel.driveHealth.length ? "SMART reports from UDisks2" : "No physical storage reported by UDisks2") : "Native storage health unavailable";
            } catch (_) {
                panel.driveHealth = [];
                panel.healthStatus = "Native storage health unavailable";
            }
        }
    }
    function toggleHealth(): void {
        healthOpen = !healthOpen;
        if (healthOpen && !healthProbe.running)
            healthProbe.exec([runtime.resourceProcess, "health"]);
        else if (!healthOpen)
            driveHealth = [];
    }
    property int selectedProcessPid: 0
    property real selectedProcessStart: 0
    // An outgoing row can remain painted without staying actionable.
    property bool processSelectionActive: false
    readonly property var selectedProcess: resourceState.processes.find(row => row.pid === selectedProcessPid && row.start === selectedProcessStart) || null
    property string processStatus: ""
    property string pendingProcessAction: ""
    property StdioCollector processActionOutput: StdioCollector {}
    property StdioCollector processActionError: StdioCollector {}
    property Process processAction: Process {
        stdout: panel.processActionOutput
        stderr: panel.processActionError
        onExited: (code, status) => {
            if (!panel.open || !panel.showProcesses)
                return;
            panel.processStatus = code === 0 ? "PROCESS ACTION SENT · READBACK REFRESHED" : panel.processActionError.text.trim().slice(0, 120) || "PROCESS ACTION FAILED";
            panel.resourceState.refreshProcesses();
        }
    }
    function chooseProcess(row): void {
        if (!row || !open || !showProcesses)
            return;
        selectedProcessPid = row.pid;
        selectedProcessStart = row.start;
        processSelectionActive = true;
        pendingProcessAction = "";
        processStatus = row.name + " · PID " + row.pid + " · " + row.state + " · priority " + row.nice + (row.owned && !row.interruptible ? " · Protected desktop process" : "");
    }
    function requestProcessAction(action: string, value = 0): void {
        const process = selectedProcess;
        if (!open || !showProcesses || !processSelectionActive || !resourceState.active || !resourceState.showProcesses || !process || !process.owned || (action !== "priority" && !process.interruptible) || processAction.running || !["pause", "resume", "terminate", "priority"].includes(action))
            return;
        if (action === "pause" || action === "terminate") {
            if (pendingProcessAction !== action) {
                pendingProcessAction = action;
                processStatus = "CONFIRM " + action.toUpperCase() + " · PID " + process.pid;
                keyboardRequested();
                return;
            }
        }
        pendingProcessAction = "";
        processStatus = "PROCESS ACTION · VERIFYING IDENTITY";
        const args = [runtime.resourceProcess, "action", action, String(process.pid), String(process.start)];
        if (action === "priority")
            args.push(String(value));
        processAction.exec(args);
    }
    function cancelProcessAction(): void {
        pendingProcessAction = "";
        processStatus = "";
    }
    function clearProcessSelection(): void {
        cancelProcessAction();
        selectedProcessPid = 0;
        selectedProcessStart = 0;
        processSelectionActive = false;
    }
    onShowProcessesChanged: {
        resourceState.showProcesses = open && showProcesses;
        if (!showProcesses) {
            processSelectionActive = false;
            cancelProcessAction();
        }
    }
    onOpenChanged: {
        resourceState.showProcesses = open && showProcesses;
        if (!open) {
            processSelectionActive = false;
            cancelProcessAction();
            healthOpen = false;
            driveHealth = [];
        }
    }
    function toggleCoreView(): void {
        showProcesses = false;
        showCores = !showCores;
    }
    visible: open
    onVisibleChanged: if (!visible && !open) {
        clearProcessSelection();
        resourceState.processes = [];
    }
    implicitHeight: layout.implicitHeight

    signal keyboardRequested
    signal revealSelection(real top, real bottom)

    function revealSelector(selector: ShellValueSelector): void {
        Qt.callLater(() => {
            if (panel.open && selector.expanded) {
                const top = selector.mapToItem(panel, 0, 0).y;
                panel.revealSelection(top, top + selector.height);
            }
        });
    }

    function activateAction(action: string): void {
        switch (action) {
        case "ResourceDashboard.refresh":
            resourceState.refresh();
            break;
        case "ResourceDashboard.interval":
            intervalSelector.toggle();
            break;
        case "ResourceDashboard.history":
            historySelector.toggle();
            break;
        case "ResourceDashboard.health":
            toggleHealth();
            break;
        case "ResourceDashboard.processes":
            showCores = false;
            showProcesses = !showProcesses;
            break;
        case "ResourceDashboard.sort":
            if (showProcesses)
                resourceState.sortByMemory = !resourceState.sortByMemory;
            break;
        case "ResourceDashboard.defaults":
            resourceState.resetSampling();
            break;
        }
    }
    readonly property string nestedBackLabel: pendingProcessAction ? "Cancel process confirmation" : processPriority.editing || diskSelector.editing || intervalSelector.editing || historySelector.editing ? "Exit resource field" : diskSelector.expanded || intervalSelector.expanded || historySelector.expanded ? "Close resource selection" : ""
    function cancelNested(): bool {
        if (pendingProcessAction) {
            cancelProcessAction();
            return true;
        }
        return processPriority.cancel() || diskSelector.cancel() || intervalSelector.cancel() || historySelector.cancel();
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (processPriority.editing || diskSelector.editing || intervalSelector.editing || historySelector.editing)
            return false;
        const editAction = [["ResourceDashboard.editInterval", intervalSelector], ["ResourceDashboard.editHistory", historySelector]].find(([id]) => runtime.shellMatchesHint(id, key, modifiers));
        if (editAction) {
            if (!autoRepeat)
                editAction[1].beginExactEdit();
            return true;
        }
        const selector = diskSelector.expanded ? diskSelector : intervalSelector.expanded ? intervalSelector : historySelector.expanded ? historySelector : null;
        if (selector) {
            if (runtime.shellNavigates("controls", "up", key, "all", modifiers))
                selector.moveHighlight(-1);
            else if (runtime.shellNavigates("controls", "down", key, "all", modifiers))
                selector.moveHighlight(1);
            else if (key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter")) {
                if (!autoRepeat)
                    selector.commit();
            } else if (key === runtime.shellKeyCode("controls", "Backspace")) {
                selector.cancel();
            }
            return true;
        }
        if (pendingProcessAction && runtime.shellMatchesHint("ResourceDashboard.confirmProcess", key, modifiers)) {
            if (!autoRepeat)
                requestProcessAction(pendingProcessAction);
            return true;
        }
        if (pendingProcessAction && runtime.shellMatchesHint("ResourceDashboard.cancelProcess", key, modifiers)) {
            if (!autoRepeat)
                cancelProcessAction();
            return true;
        }
        if (showProcesses && processSelectionActive && selectedProcess) {
            for (const [id, action] of [["ResourceDashboard.pause", "pause"], ["ResourceDashboard.resume", "resume"], ["ResourceDashboard.terminate", "terminate"]]) {
                if (runtime.shellMatchesHint(id, key, modifiers)) {
                    if (!autoRepeat)
                        requestProcessAction(action);
                    return true;
                }
            }
            if (runtime.shellMatchesHint("ResourceDashboard.priority", key, modifiers)) {
                if (!autoRepeat)
                    processPriority.beginEdit();
                return true;
            }
        }
        for (const action of ["refresh", "interval", "history", "processes", "sort", "defaults", "disk", "health"]) {
            const id = "ResourceDashboard." + action;
            if (runtime.shellMatchesHint(id, key, modifiers)) {
                if (!autoRepeat) {
                    switch (action) {
                    case "refresh":
                        refreshResources.trigger();
                        break;
                    case "defaults":
                        resetSampling.trigger();
                        break;
                    case "disk":
                        diskSelector.toggle();
                        break;
                    case "processes":
                        processesAction.trigger();
                        break;
                    case "sort":
                        if (sortAction.visible)
                            sortAction.trigger();
                        break;
                    case "health":
                        healthAction.trigger();
                        break;
                    default:
                        activateAction(id);
                        break;
                    }
                }
                return true;
            }
        }
        if (showProcesses && !pendingProcessAction && resourceState.processes.length > 0) {
            if (runtime.shellNavigates("controls", "down", key, "all", modifiers) || runtime.shellNavigates("controls", "up", key, "all", modifiers)) {
                if (!autoRepeat) {
                    const index = resourceState.processes.findIndex(row => row.pid === selectedProcessPid && row.start === selectedProcessStart);
                    const delta = runtime.shellNavigates("controls", "down", key, "all", modifiers) ? 1 : -1;
                    chooseProcess(resourceState.processes[Math.max(0, Math.min(resourceState.processes.length - 1, index + delta))]);
                }
                return true;
            }
        }
        if (runtime.shellMatchesHint("ResourceDashboard.toggleCores", key, modifiers)) {
            if (!autoRepeat)
                coresAction.trigger();
            return true;
        }
        return false;
    }
    function openView(): void {
        open = true;
        keyboardRequested();
    }
    function closeView(): void {
        cancelNested();
        open = false;
        keyboardRequested();
    }

    Column {
        id: layout
        width: parent.width
        spacing: panel.theme.spacing3

        DetailHero {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            glyph: DesktopIcons.glyphFor("resources")
            glyphFont: "Symbols Nerd Font"
            glyphColor: panel.theme.roleColor("resources")
            eyebrow: "Performance / live"
            title: "Resources"
            detail: "CPU · Memory · GPU · Temperature · Network · Disk · Last " + panel.resourceState.historySeconds + "s"
            actions: [
                ShellUtilityAction {
                    id: resetSampling
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("reset")
                    title: "Restore sampling defaults"
                    shortcut: panel.runtime.shellHint("ResourceDashboard.defaults")
                    enabled: panel.resourceState.preferences.hasOverrides
                    onActivated: {
                        panel.cancelNested();
                        panel.resourceState.resetSampling();
                    }
                },
                ShellUtilityAction {
                    id: refreshResources
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    icon: DesktopIcons.actionGlyph("refresh")
                    title: "Refresh resources"
                    shortcut: panel.runtime.shellHint("ResourceDashboard.refresh")
                    onActivated: panel.activateAction("ResourceDashboard.refresh")
                }
            ]
        }

        ShellValueSelector {
            id: diskSelector
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            title: "Storage filesystem"
            shortcut: panel.runtime.shellHint("ResourceDashboard.disk")
            confirmShortcut: panel.runtime.shellHint("SystemContent.legend.activate_confirm")
            options: panel.resourceState.disks.map(entry => entry.target + " · " + entry.source)
            selectedIndex: panel.resourceState.disks.findIndex(entry => entry.target === panel.resourceState.diskTarget)
            onOpened: {
                intervalSelector.cancel();
                historySelector.cancel();
                panel.revealSelector(diskSelector);
            }
            onChosen: index => panel.resourceState.selectDisk(index)
        }

        ShellSection {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            title: "Storage health"
            ShellAction {
                id: healthAction
                width: parent.width
                height: Math.max(panel.theme.minActionTarget, implicitHeight)
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: panel.healthOpen ? "Hide SMART readback" : "Inspect SMART readback"
                icon: "󰋊"
                shortcut: panel.runtime.shellHint("ResourceDashboard.health")
                onActivated: panel.toggleHealth()
            }
            ShellText {
                visible: panel.healthOpen
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                text: panel.healthProbe.running ? "Reading native storage health…" : panel.healthStatus
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
            Repeater {
                model: panel.healthOpen ? panel.driveHealth : []
                delegate: ShellText {
                    required property var modelData
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: modelData.model + " · " + (!modelData.supported ? "SMART unavailable" : modelData.failing ? "SMART failure reported" : modelData.badAttributes > 0 ? modelData.badAttributes + " failing SMART attributes" : "No failure reported") + (modelData.temperatureC !== null ? " · " + modelData.temperatureC + " °C" : "")
                    textRole: ShellText.Supporting
                    textFormat: Text.PlainText
                    color: modelData.failing || modelData.badAttributes > 0 ? panel.theme.warning : panel.theme.textMuted
                    wrapMode: Text.WordWrap
                }
            }
        }

        GridLayout {
            id: primaryMetrics
            width: parent.width
            columnSpacing: panel.theme.spacing3
            rowSpacing: panel.theme.spacing3
            columns: Math.max(1, Math.min(3, Math.floor((width + columnSpacing) / (panel.theme.fontSize(210) + columnSpacing))))
            uniformCellWidths: true
            uniformCellHeights: true
            readonly property var metrics: [
                {
                    title: "CPU",
                    glyph: "󰍛",
                    role: "resources",
                    fraction: panel.resourceState.cpuPercent,
                    known: panel.resourceState.cpuSampleReady,
                    detail: "Processor activity",
                    history: panel.resourceState.cpuHistory
                },
                {
                    title: "Memory",
                    glyph: "󰘚",
                    role: "connectivity",
                    fraction: panel.resourceState.memoryPercent,
                    known: panel.resourceState.memoryTotal > 0,
                    detail: panel.resourceState.kibString(panel.resourceState.memoryUsed) + " / " + panel.resourceState.kibString(panel.resourceState.memoryTotal),
                    history: panel.resourceState.memoryHistory
                },
                {
                    title: "Storage",
                    glyph: "󰋊",
                    role: "positive",
                    fraction: panel.resourceState.diskPercent,
                    known: panel.resourceState.diskTotal > 0,
                    detail: panel.resourceState.diskTotal > 0 ? panel.resourceState.kibString(panel.resourceState.diskUsed) + " / " + panel.resourceState.kibString(panel.resourceState.diskTotal) : "Capacity unavailable",
                    history: panel.resourceState.diskHistory,
                    maximum: Math.max(131072, ...panel.resourceState.diskHistory),
                    io: true
                }
            ]
            Repeater {
                id: primaryMetricCards
                model: primaryMetrics.metrics.length
                delegate: ShellSurface {
                    id: metricTile
                    required property int index
                    readonly property var metric: primaryMetrics.metrics[index]
                    Layout.columnSpan: primaryMetrics.columns === 2 && index === 2 ? 2 : 1
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumWidth: 1
                    Layout.preferredWidth: (primaryMetrics.width - (primaryMetrics.columns - 1) * primaryMetrics.columnSpacing) / primaryMetrics.columns
                    implicitHeight: metricContent.implicitHeight + panel.theme.spacing4 * 2
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: panel.theme.radiusLarge
                    readonly property color metricColor: panel.theme.roleColor(metric.role)
                    fillColor: panel.theme.blend(panel.theme.groupBase, metricColor, panel.theme.dark ? 0.08 : 0.045)
                    Column {
                        id: metricContent
                        width: parent.width - panel.theme.spacing4 * 2
                        anchors.centerIn: parent
                        spacing: panel.theme.spacing2
                        Row {
                            spacing: panel.theme.spacing2
                            Text {
                                text: metricTile.metric.glyph
                                color: metricTile.metricColor
                                font.family: "Symbols Nerd Font"
                                font.pixelSize: panel.theme.iconRegular
                            }
                            ShellText {
                                runtime: panel.runtime
                                theme: panel.theme
                                text: metricTile.metric.title
                                textRole: ShellText.Section
                            }
                        }
                        ResourceGauge {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: Math.min(parent.width, implicitWidth)
                            height: width
                            theme: panel.theme
                            motion: panel.motion
                            value: metricTile.metric.fraction
                            known: metricTile.metric.known
                            accentColor: metricTile.metricColor
                        }
                        ShellText {
                            width: parent.width
                            runtime: panel.runtime
                            theme: panel.theme
                            text: metricTile.metric.known ? metricTile.metric.detail : "Unavailable or sampling"
                            textRole: ShellText.Supporting
                            wrapMode: Text.WordWrap
                        }
                        ShellText {
                            width: parent.width
                            runtime: panel.runtime
                            theme: panel.theme
                            text: metricTile.metric.io ? (panel.resourceState.diskIoKnown ? "↓ " + panel.resourceState.speedString(panel.resourceState.diskRead) + " · ↑ " + panel.resourceState.speedString(panel.resourceState.diskWrite) : "Device I/O unavailable or sampling") : "Utilisation history"
                            textRole: ShellText.Utility
                            wrapMode: Text.WordWrap
                        }
                        ResourceHistoryGraph {
                            width: parent.width
                            height: panel.theme.fontSize(80)
                            runtime: panel.runtime
                            theme: panel.theme
                            label: metricTile.metric.title
                            currentText: ""
                            showHeader: false
                            graphColor: metricTile.metricColor
                            values: metricTile.metric.history || []
                            maximum: metricTile.metric.maximum || 1
                            sampleLimit: panel.resourceState.historyLength
                        }
                    }
                }
            }
        }

        ShellSurface {
            width: parent.width
            height: traffic.implicitHeight + panel.theme.spacing3 * 2
            theme: panel.theme
            motion: panel.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: panel.theme.radiusMedium

            Grid {
                id: traffic
                width: parent.width - panel.theme.spacing3 * 2
                anchors.centerIn: parent
                columns: width >= panel.theme.fontSize(360) ? 2 : 1
                columnSpacing: panel.theme.spacing4
                rowSpacing: panel.theme.spacing3

                Repeater {
                    model: [
                        {
                            title: "↓ Receiving",
                            value: panel.resourceState.networkInterface ? panel.resourceState.speedString(panel.resourceState.networkDownload) : "N/A",
                            subtitle: panel.resourceState.networkInterface || "No active interface",
                            role: "connectivity",
                            history: panel.resourceState.receiveHistory
                        },
                        {
                            title: "↑ Sending",
                            value: panel.resourceState.networkInterface ? panel.resourceState.speedString(panel.resourceState.networkUpload) : "N/A",
                            subtitle: "Outgoing traffic",
                            role: "resources",
                            history: panel.resourceState.sendHistory
                        }
                    ]
                    delegate: Column {
                        id: metricColumn
                        required property var modelData
                        width: (traffic.width - traffic.columnSpacing * (traffic.columns - 1)) / traffic.columns
                        spacing: 2
                        Text {
                            text: metricColumn.modelData.title
                            color: panel.theme.textMuted
                            font.family: panel.runtime.fontSans
                            font.pixelSize: panel.theme.fontSize(10)
                        }
                        Text {
                            width: parent.width
                            text: metricColumn.modelData.value
                            color: panel.theme.textStrong
                            font.family: panel.runtime.fontMono
                            font.pixelSize: panel.theme.fontReadback
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: metricColumn.modelData.subtitle
                            color: panel.theme.textMuted
                            font.family: panel.runtime.fontSans
                            font.pixelSize: panel.theme.fontUtility
                            elide: Text.ElideRight
                        }
                        ResourceHistoryGraph {
                            width: parent.width
                            height: panel.theme.fontSize(66)
                            runtime: panel.runtime
                            theme: panel.theme
                            label: metricColumn.modelData.title
                            currentText: ""
                            showHeader: false
                            graphColor: panel.theme.roleColor(metricColumn.modelData.role)
                            values: metricColumn.modelData.history
                            maximum: Math.max(131072, ...panel.resourceState.receiveHistory, ...panel.resourceState.sendHistory)
                            sampleLimit: panel.resourceState.historyLength
                        }
                    }
                }
            }
        }

        Flow {
            width: parent.width
            spacing: panel.theme.spacing3
            Repeater {
                model: [
                    {
                        label: "GPU",
                        value: panel.resourceState.gpuPercent >= 0 ? Math.round(panel.resourceState.gpuPercent) + "%" : "",
                        role: "resources"
                    },
                    {
                        label: "CPU temperature",
                        value: panel.resourceState.cpuTemperature >= 0 ? panel.resourceState.cpuTemperature.toFixed(1) + "°C" : "",
                        role: "temperature"
                    },
                    {
                        label: "GPU temperature",
                        value: panel.resourceState.gpuTemperature >= 0 ? panel.resourceState.gpuTemperature.toFixed(1) + "°C" : "",
                        role: "temperature"
                    }
                ].filter(sensor => sensor.value.length > 0)
                delegate: ShellSurface {
                    id: sensor
                    required property var modelData
                    width: sensorReadback.implicitWidth + panel.theme.spacing3 * 2
                    height: sensorReadback.implicitHeight + panel.theme.spacing2 * 2
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Group
                    cornerRadius: height / 2
                    ShellText {
                        id: sensorReadback
                        anchors.centerIn: parent
                        runtime: panel.runtime
                        theme: panel.theme
                        text: sensor.modelData.label + " · " + sensor.modelData.value
                        color: panel.theme.readableRoleColor(sensor.modelData.role)
                        textRole: ShellText.Readback
                    }
                }
            }
        }
        Flow {
            id: resourceActionsFlow
            width: parent.width
            height: childrenRect.height
            spacing: panel.theme.spacing2
            readonly property bool shareLine: width >= panel.theme.fontSize(260) + modeActions.naturalWidth + spacing
            readonly property var unavailable: [panel.resourceState.gpuPercent < 0 ? "GPU load" : "", panel.resourceState.cpuTemperature < 0 ? "CPU temperature" : "", panel.resourceState.gpuTemperature < 0 ? "GPU temperature" : ""].filter(Boolean)
            Column {
                width: resourceActionsFlow.shareLine ? Math.max(1, resourceActionsFlow.width - modeActions.width - resourceActionsFlow.spacing) : resourceActionsFlow.width
                spacing: panel.theme.spacing1
                ShellText {
                    visible: parent.parent.unavailable.length > 0
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Unavailable: " + parent.parent.unavailable.join(" · ")
                    textRole: ShellText.Supporting
                    wrapMode: Text.WordWrap
                }
                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Pressure (10s) · CPU " + (panel.resourceState.cpuPressure >= 0 ? panel.resourceState.cpuPressure.toFixed(2) + "%" : "N/A") + " · Memory " + (panel.resourceState.memoryPressure >= 0 ? panel.resourceState.memoryPressure.toFixed(2) + "%" : "N/A") + " · I/O " + (panel.resourceState.ioPressure >= 0 ? panel.resourceState.ioPressure.toFixed(2) + "%" : "N/A") + " · Fan " + (panel.resourceState.fanRpm >= 0 ? panel.resourceState.fanRpm + " RPM" : "N/A")
                    color: panel.theme.textMuted
                    wrapMode: Text.WordWrap
                }
            }
            CenteredActionFlow {
                id: modeActions
                width: Math.min(resourceActionsFlow.width, naturalWidth)
                motion: panel.motion
                spacing: panel.theme.spacing2
                ShellAction {
                    id: coresAction
                    width: Math.min(parent.width, implicitWidth)
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    icon: "󰍛"
                    title: "Logical cores"
                    active: panel.showCores
                    shortcut: panel.runtime.shellHint("ResourceDashboard.toggleCores")
                    onActivated: panel.toggleCoreView()
                }
                ShellAction {
                    id: processesAction
                    width: Math.min(parent.width, implicitWidth)
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    icon: "󰓅"
                    title: "Processes"
                    active: panel.showProcesses
                    shortcut: panel.runtime.shellHint("ResourceDashboard.processes")
                    onActivated: panel.activateAction("ResourceDashboard.processes")
                }
                ShellAction {
                    id: sortAction
                    visible: panel.showProcesses
                    width: Math.min(parent.width, implicitWidth)
                    height: implicitHeight
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    title: panel.resourceState.sortByMemory ? "Sort: memory" : "Sort: CPU"
                    icon: "󰒺"
                    essentialLabel: true
                    shortcut: panel.runtime.shellHint("ResourceDashboard.sort")
                    onActivated: panel.activateAction("ResourceDashboard.sort")
                }
            }
        }

        ShellSurface {
            visible: panel.detailsProgress > 0.001
            width: parent.width
            height: panel.detailsProgress * (historyContent.implicitHeight + panel.theme.spacing3 * 2)
            opacity: Math.min(1, panel.detailsProgress * 2)
            clipContentToShape: true
            theme: panel.theme
            motion: panel.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: panel.theme.radiusMedium

            Column {
                id: historyContent
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: panel.theme.spacing3
                spacing: panel.theme.spacing2

                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: panel.showProcesses ? (panel.resourceState.sortByMemory ? "Top processes · memory" : "Top processes · CPU average") : "Logical cores · " + panel.resourceState.coreUsage.length + " active counters"
                    textRole: ShellText.Section
                    wrapMode: Text.WordWrap
                }

                Item {
                    id: historyBody
                    width: parent.width
                    height: processBody.implicitHeight * panel.processReveal + coreGrid.implicitHeight * panel.coreReveal
                    implicitHeight: height
                    clip: true
                    Column {
                        id: processBody
                        enabled: panel.showProcesses
                        visible: panel.processReveal > 0.001
                        opacity: Math.max(0, Math.min(1, (panel.processReveal - 0.15) / 0.65))
                        width: parent.width
                        spacing: 3
                        Row {
                            id: processHeader
                            width: parent.width
                            spacing: panel.theme.spacing2
                            Repeater {
                                model: ["PID", "Process", "CPU avg", "Memory"]
                                delegate: ShellText {
                                    required property int index
                                    required property string modelData
                                    width: index === 1 ? Math.max(1, processHeader.width - panel.theme.fontSize(230) - processHeader.spacing * 3) : panel.theme.fontSize(index === 0 ? 80 : 75)
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    text: modelData
                                    textRole: ShellText.Utility
                                }
                            }
                        }
                        Repeater {
                            model: panel.processReveal > 0.001 ? panel.resourceState.processes : []
                            delegate: ShellAction {
                                id: processRow
                                required property var modelData
                                width: parent.width
                                height: Math.max(40, implicitHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: modelData.pid + " · " + modelData.name + " · CPU " + modelData.cpu.toFixed(1) + "% · RAM " + modelData.memory.toFixed(1) + "%" + (modelData.vramBytes === null ? "" : " · VRAM " + (modelData.vramBytes / 1048576).toFixed(1) + " MiB")
                                active: panel.processSelectionActive && modelData.pid === panel.selectedProcessPid && modelData.start === panel.selectedProcessStart
                                Accessible.name: "Select process " + modelData.name + ", PID " + modelData.pid
                                onActivated: panel.chooseProcess(modelData)
                            }
                        }
                        ShellText {
                            visible: panel.selectedProcess !== null
                            width: parent.width
                            runtime: panel.runtime
                            theme: panel.theme
                            text: panel.processStatus || (panel.selectedProcess?.name || "") + " · " + (!panel.selectedProcess?.owned ? "Read-only system process" : panel.selectedProcess?.interruptible ? "User owned" : "Protected desktop process")
                            textRole: ShellText.Utility
                            wrapMode: Text.WordWrap
                        }
                        Row {
                            visible: panel.selectedProcess !== null
                            width: parent.width
                            spacing: panel.theme.spacing2
                            ShellAction {
                                width: Math.max(1, (parent.width - parent.spacing) / 2)
                                height: Math.max(40, implicitHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: panel.pendingProcessAction === "pause" ? "Confirm pause" : panel.selectedProcess?.state === "T" ? "Resume" : "Pause"
                                icon: panel.pendingProcessAction === "pause" ? DesktopIcons.actionGlyph("confirm") : panel.selectedProcess?.state === "T" ? "󰐊" : "󰏤"
                                shortcut: panel.runtime.shellHint(panel.pendingProcessAction === "pause" ? "ResourceDashboard.confirmProcess" : panel.selectedProcess?.state === "T" ? "ResourceDashboard.resume" : "ResourceDashboard.pause")
                                enabled: panel.processSelectionActive && !!panel.selectedProcess?.interruptible && !panel.processAction.running
                                onActivated: panel.requestProcessAction(panel.pendingProcessAction === "pause" ? "pause" : panel.selectedProcess?.state === "T" ? "resume" : "pause")
                            }
                            ShellAction {
                                width: Math.max(1, (parent.width - parent.spacing) / 2)
                                height: Math.max(40, implicitHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                title: panel.pendingProcessAction === "terminate" ? "Confirm terminate" : "Terminate"
                                icon: DesktopIcons.actionGlyph(panel.pendingProcessAction === "terminate" ? "confirm" : "delete")
                                shortcut: panel.runtime.shellHint(panel.pendingProcessAction === "terminate" ? "ResourceDashboard.confirmProcess" : "ResourceDashboard.terminate")
                                enabled: panel.processSelectionActive && !!panel.selectedProcess?.interruptible && !panel.processAction.running
                                onActivated: panel.requestProcessAction("terminate")
                            }
                        }
                        ShellEditableAction {
                            id: processPriority
                            enabled: panel.processSelectionActive
                            visible: !!panel.selectedProcess?.owned
                            width: parent.width
                            runtime: panel.runtime
                            theme: panel.theme
                            motion: panel.motion
                            title: "Process scheduling priority"
                            readbackText: "Priority (nice) " + (panel.selectedProcess?.nice ?? "–")
                            editShortcut: panel.runtime.shellHint("ResourceDashboard.priority")
                            unit: ""
                            value: panel.selectedProcess?.nice ?? 0
                            minimum: -20
                            maximum: 19
                            wholeNumber: true
                            onValueCommitted: next => panel.requestProcessAction("priority", next)
                            onEditEnded: panel.keyboardRequested()
                        }
                        ShellText {
                            visible: !panel.resourceState.processesAvailable
                            runtime: panel.runtime
                            theme: panel.theme
                            text: "Sampling process counters…"
                            color: panel.theme.textMuted
                        }
                    }

                    Grid {
                        id: coreGrid
                        visible: panel.coreReveal > 0.001
                        opacity: Math.max(0, Math.min(1, (panel.coreReveal - 0.15) / 0.65))
                        width: parent.width
                        columns: Math.min(8, Math.max(1, panel.resourceState.coreUsage.length), Math.max(1, Math.floor(width / panel.theme.fontSize(88))))
                        readonly property int rowCount: Math.max(1, Math.ceil(Math.min(32, panel.resourceState.coreUsage.length) / columns))
                        columnSpacing: panel.theme.spacing2
                        rowSpacing: panel.theme.spacing2
                        Repeater {
                            model: panel.coreReveal > 0.001 ? panel.resourceState.coreUsage.slice(0, 32) : []
                            delegate: ShellSurface {
                                id: coreTile
                                required property var modelData
                                readonly property bool hasSample: modelData.utilisation >= 0
                                readonly property real usage: hasSample ? modelData.utilisation : 0
                                width: (coreGrid.width - (coreGrid.columns - 1) * coreGrid.columnSpacing) / coreGrid.columns
                                height: panel.theme.fontSize(36)
                                theme: panel.theme
                                motion: panel.motion
                                surfaceLayer: ShellSurface.Control
                                cornerRadius: panel.theme.radiusSmall
                                fillColor: panel.theme.blend(panel.theme.controlBase, usage >= 0.8 ? panel.theme.warning : panel.theme.roleColor("resources"), 0.06 + usage * 0.30)
                                Row {
                                    anchors {
                                        fill: parent
                                        leftMargin: panel.theme.spacing2
                                        rightMargin: panel.theme.spacing2
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "C" + String(coreTile.modelData.index).padStart(2, "0")
                                        color: panel.theme.textMuted
                                        font.family: panel.runtime.fontMono
                                        font.pixelSize: panel.theme.fontUtility
                                    }
                                    Item {
                                        width: Math.max(0, parent.width - panel.theme.fontSize(66))
                                        height: 1
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: coreTile.hasSample ? Math.round(coreTile.usage * 100) + "%" : "··"
                                        color: coreTile.usage >= 0.8 ? panel.theme.readableRoleColor("warning") : panel.theme.textStrong
                                        font.family: panel.runtime.fontMono
                                        font.pixelSize: panel.theme.fontSize(coreGrid.rowCount <= 2 ? 10 : 9)
                                        font.weight: Font.DemiBold
                                    }
                                }
                                Rectangle {
                                    anchors {
                                        left: parent.left
                                        bottom: parent.bottom
                                    }
                                    width: Math.min(parent.width, Math.max(0, parent.width * coreTile.usage))
                                    height: 3
                                    color: coreTile.usage >= 0.8 ? panel.theme.warning : panel.theme.roleColor("resources")
                                    radius: 1.5
                                }
                            }
                        }
                    }
                }
            }
        }

        Row {
            width: parent.width
            spacing: panel.theme.spacing2
            ShellSurface {
                width: Math.max(1, (parent.width - parent.spacing) / 2)
                height: samplingGroup.implicitHeight + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Column {
                    id: samplingGroup
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing2
                    ShellText {
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "Sampling interval"
                        textRole: ShellText.Supporting
                    }
                    ShellValueSelector {
                        id: intervalSelector
                        showTitle: false
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "Sampling interval"
                        shortcut: panel.runtime.shellHint("ResourceDashboard.interval")
                        confirmShortcut: panel.runtime.shellHint("SystemContent.legend.activate_confirm")
                        readonly property var values: [...new Set([...panel.runtime.constraints.resourceSampling.intervalSeconds.values, panel.resourceState.intervalSeconds])].sort((a, b) => a - b)
                        options: values.map(value => value + "s")
                        selectedIndex: values.indexOf(panel.resourceState.intervalSeconds)
                        exactEditable: true
                        editShortcut: panel.runtime.shellHint("ResourceDashboard.editInterval")
                        exactText: panel.resourceState.intervalSeconds + "s"
                        editText: String(panel.resourceState.intervalSeconds)
                        validateExact: text => NumericValue.parse(text, panel.runtime.constraints.resourceSampling.intervalSeconds.min, panel.runtime.constraints.resourceSampling.intervalSeconds.max, true)
                        onExactCommitted: value => panel.resourceState.setInterval(Number(value))
                        onEditEnded: panel.keyboardRequested()
                        onOpened: {
                            historySelector.cancel();
                            diskSelector.cancel();
                            panel.revealSelector(intervalSelector);
                        }
                        onChosen: index => panel.resourceState.setInterval(values[index])
                    }
                }
            }
            ShellSurface {
                width: Math.max(1, (parent.width - parent.spacing) / 2)
                height: historyGroup.implicitHeight + panel.theme.spacing3 * 2
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                fillColor: panel.theme.expressiveSurfaceStrong
                cornerRadius: panel.theme.radiusMedium
                Column {
                    id: historyGroup
                    anchors.centerIn: parent
                    width: Math.max(1, parent.width - panel.theme.spacing3 * 2)
                    spacing: panel.theme.spacing2
                    ShellText {
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        text: "History length"
                        textRole: ShellText.Supporting
                    }
                    ShellValueSelector {
                        id: historySelector
                        showTitle: false
                        width: parent.width
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        title: "History length"
                        shortcut: panel.runtime.shellHint("ResourceDashboard.history")
                        confirmShortcut: panel.runtime.shellHint("SystemContent.legend.activate_confirm")
                        readonly property var values: [...new Set([...panel.runtime.constraints.resourceSampling.historyLength.values, panel.resourceState.historyLength])].sort((a, b) => a - b)
                        options: values.map(value => value + " samples")
                        selectedIndex: values.indexOf(panel.resourceState.historyLength)
                        exactEditable: true
                        editShortcut: panel.runtime.shellHint("ResourceDashboard.editHistory")
                        exactText: panel.resourceState.historyLength + " samples"
                        editText: String(panel.resourceState.historyLength)
                        validateExact: text => NumericValue.parse(text, panel.runtime.constraints.resourceSampling.historyLength.min, panel.runtime.constraints.resourceSampling.historyLength.max, true)
                        onExactCommitted: value => panel.resourceState.setHistory(Number(value))
                        onEditEnded: panel.keyboardRequested()
                        onOpened: {
                            intervalSelector.cancel();
                            diskSelector.cancel();
                            panel.revealSelector(historySelector);
                        }
                        onChosen: index => panel.resourceState.setHistory(values[index])
                    }
                }
            }
        }
    }
}
