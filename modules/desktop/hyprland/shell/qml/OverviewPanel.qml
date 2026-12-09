pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Hyprland
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons
import "WindowGroupTargets.js" as WindowGroupTargets

Item {
    id: overview
    // Pre-constructed content hosted by the single permanent modal layer.
    property var screen: null

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property bool open: false
    property bool closing: false
    // Workspace activation can cause the compositor to hand the keyboard to
    // a toplevel, even while our overview layer is still visible. Reassert
    // layer-shell keyboard interactivity without closing the overview.
    property bool keyboardFocusRefreshing: false
    property int selectedIndex: 0
    property string selectedAddress: ""
    property bool moveMode: false
    property bool showAllWorkspaces: true
    property int browsedWorkspace: 1
    property bool movePending: false
    property int destinationWorkspace: 1
    property int pendingWorkspace: 0
    property var moveTarget: null
    property string statusText: ""
    property var actionTarget: null
    property bool actionPending: false
    property string actionKind: ""
    property bool actionExpected: false
    property string actionGroupTarget: ""
    property bool ruleEditorOpen: false
    property string ruleClass: ""
    property var ruleOverrides: ({})
    property string ruleStatus: ""
    property int ruleSizeWidth: 900
    property int ruleSizeHeight: 600
    readonly property var classRule: ruleOverrides[ruleClass] || ({})
    readonly property bool ruleClassValid: /^[A-Za-z0-9._-]{1,96}$/.test(ruleClass) && !["hyprland", "quickshell", "desktop-shell", "desktopshellthemeswitch"].includes(ruleClass.toLowerCase())
    property Process ruleProcess: Process {
        stdout: StdioCollector {
            id: ruleOutput
        }
        stderr: StdioCollector {
            id: ruleError
        }
        onExited: (code, status) => {
            if (code !== 0) {
                overview.ruleStatus = ruleError.text.trim().slice(0, 150) || "Native app rule could not be applied";
                return;
            }
            try {
                const state = JSON.parse(ruleOutput.text);
                overview.ruleOverrides = state.overrides || {};
                const dimensions = overview.ruleOverrides[overview.ruleClass]?.size;
                if (overview.ruleEditorOpen && Array.isArray(dimensions) && dimensions.length === 2) {
                    overview.ruleSizeWidth = dimensions[0];
                    overview.ruleSizeHeight = dimensions[1];
                }
                overview.ruleStatus = overview.ruleOperation === "status" ? "Explicit runtime rules read from Hyprland Lua" : "Native rule applied · reopening the application may be required";
            } catch (_) {
                overview.ruleStatus = "Invalid native rule readback";
            }
        }
    }
    property string ruleOperation: "status"
    function fetchRules(): void {
        if (!ruleProcess.running && runtime.windowRules) {
            ruleOperation = "status";
            ruleProcess.exec([runtime.windowRules, "status"]);
        }
    }
    function editAppRules(): void {
        if (!chosenWindow || moveMode || movePending)
            return;
        const name = String((chosenWindow.lastIpcObject || {}).class || "");
        if (!/^[A-Za-z0-9._-]{1,96}$/.test(name))
            return;
        ruleClass = name;
        const dimensions = chosenWindow.lastIpcObject?.size || [900, 600];
        ruleSizeWidth = Math.round(dimensions[0]);
        ruleSizeHeight = Math.round(dimensions[1]);
        ruleEditorOpen = true;
        fetchRules();
        keyboard.forceActiveFocus();
    }
    function closeAppRules(): void {
        ruleEditorOpen = false;
        ruleStatus = "";
        keyboard.forceActiveFocus();
    }
    function updateAppRule(property: string, value: string): void {
        if (!ruleClassValid || ruleProcess.running || !["float", "no_screen_share", "workspace", "monitor", "size", "opacity"].includes(property))
            return;
        ruleOperation = "set";
        ruleStatus = "Updating native Hyprland application rule…";
        ruleProcess.exec([runtime.windowRules, "set", ruleClass, property, value]);
    }
    function clearAppRules(): void {
        if (!ruleClassValid || ruleProcess.running)
            return;
        ruleOperation = "reset";
        ruleStatus = "Restoring Nix-declared application behaviour…";
        ruleProcess.exec([runtime.windowRules, "reset", ruleClass, "all"]);
    }
    readonly property var chosenWindow: windows.find(toplevel => windowAddress(toplevel) === selectedAddress) || (selectedIndex >= 0 && selectedIndex < windows.length ? windows[selectedIndex] : null)
    readonly property bool chosenFloating: !!(chosenWindow && (chosenWindow.lastIpcObject || {}).floating)
    readonly property bool chosenPinned: !!(chosenWindow && (chosenWindow.lastIpcObject || {}).pinned)
    readonly property bool chosenGrouped: !!(chosenWindow && ((chosenWindow.lastIpcObject || {}).grouped || []).length > 0)
    readonly property bool chosenGroupHasTabs: !!(chosenWindow && ((chosenWindow.lastIpcObject || {}).grouped || []).length > 1)
    readonly property var leftGroupTarget: WindowGroupTargets.nearestGroup(allWindows, chosenWindow, "l")
    readonly property var rightGroupTarget: WindowGroupTargets.nearestGroup(allWindows, chosenWindow, "r")
    function joinGroup(direction: string): void {
        const target = direction === "l" ? leftGroupTarget : direction === "r" ? rightGroupTarget : null;
        if (!target || moveMode || movePending || actionPending)
            return;
        const address = windowAddress(chosenWindow);
        if (!/^0x[0-9a-f]+$/i.test(address))
            return;
        actionTarget = chosenWindow;
        actionGroupTarget = target.address;
        actionKind = "joinGroup";
        actionExpected = true;
        actionPending = true;
        statusText = "JOINING NATIVE WINDOW GROUP…";
        Hyprland.dispatch('hl.dsp.window.move({ window = "address:' + address + '", into_group = "' + direction + '" })');
        Qt.callLater(() => Hyprland.refreshToplevels());
        actionTimeout.restart();
    }
    function cycleGroup(forward: bool): void {
        if (!chosenGroupHasTabs || moveMode || movePending || actionPending)
            return;
        const address = windowAddress(chosenWindow);
        if (!/^0x[0-9a-f]+$/i.test(address))
            return;
        Hyprland.dispatch('hl.dsp.group.' + (forward ? 'next' : 'prev') + '({ window = "address:' + address + '" })');
        Qt.callLater(() => Hyprland.refreshToplevels());
    }
    property var workspaceLayouts: ({
            overrides: {},
            current: {}
        })
    readonly property int layoutWorkspace: showAllWorkspaces ? focusedWorkspace : browsedWorkspace
    readonly property string currentWorkspaceLayout: workspaceLayouts.overrides[String(layoutWorkspace)] || workspaceLayouts.current[String(layoutWorkspace)] || ""
    readonly property bool layoutBusy: layoutProcess.running
    property Process layoutProcess: Process {
        stdout: StdioCollector {
            id: layoutOutput
        }
        stderr: StdioCollector {
            id: layoutError
        }
        onExited: (code, status) => {
            if (code !== 0) {
                overview.statusText = layoutError.text.trim() || "NATIVE WORKSPACE LAYOUT UNAVAILABLE";
                overviewFeedback.restart();
                return;
            }
            try {
                overview.workspaceLayouts = JSON.parse(layoutOutput.text);
                if (overview.layoutOperation !== "status") {
                    overview.statusText = "WORKSPACE LAYOUT APPLIED";
                    overviewFeedback.restart();
                }
            } catch (_) {
                overview.statusText = "INVALID WORKSPACE LAYOUT READBACK";
                overviewFeedback.restart();
            }
        }
    }
    readonly property var layoutOptions: [
        {
            value: "dwindle",
            title: "Dwindle",
            action: "OverviewPanel.layoutDwindle"
        },
        {
            value: "master",
            title: "Master",
            action: "OverviewPanel.layoutMaster"
        },
        {
            value: "scrolling",
            title: "Scrolling",
            action: "OverviewPanel.layoutScrolling"
        },
        {
            value: "monocle",
            title: "Monocle",
            action: "OverviewPanel.layoutMonocle"
        }
    ]
    property string layoutOperation: "status"
    function updateWorkspaceLayout(layout: string): void {
        if (!open || layoutProcess.running || !runtime.workspaceLayouts)
            return;
        layoutOperation = "set";
        layoutProcess.exec([runtime.workspaceLayouts, "set", String(layoutWorkspace), layout]);
    }
    function refreshWorkspaceLayouts(): void {
        if (layoutProcess.running || !runtime.workspaceLayouts)
            return;
        layoutOperation = "status";
        layoutProcess.exec([runtime.workspaceLayouts, "status"]);
    }

    readonly property var allWindows: Hyprland.toplevels.values.filter(toplevel => {
        if (!toplevel || !toplevel.workspace || toplevel.workspace.id <= 0)
            return false;
        // Some compositor helper surfaces are exposed as toplevels without an app identity.
        const info = toplevel.lastIpcObject || {};
        return Boolean(info.class || (toplevel.wayland && toplevel.wayland.appId));
    }).sort((left, right) => left.workspace.id - right.workspace.id || left.title.localeCompare(right.title))
    readonly property var windows: showAllWorkspaces ? allWindows : allWindows.filter(toplevel => toplevel.workspace && toplevel.workspace.id === browsedWorkspace)
    readonly property int focusedWorkspace: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
    readonly property string scopeLabel: showAllWorkspaces ? "All workspaces" : "Workspace " + browsedWorkspace

    visible: open || closing
    anchors.fill: parent

    onFocusedWorkspaceChanged: {
        if (!open)
            return;
        keyboardFocusRefreshing = true;
        Qt.callLater(() => {
            keyboardFocusRefreshing = false;
            if (open)
                keyboard.forceActiveFocus();
        });
    }

    function windowAddress(toplevel: var): string {
        return toplevel ? String((toplevel.lastIpcObject || {}).address || "") : "";
    }

    function chooseIndex(index: int): void {
        if (windows.length === 0) {
            selectedIndex = 0;
            selectedAddress = "";
            return;
        }
        const next = Math.max(0, Math.min(windows.length - 1, index));
        selectedAddress = windowAddress(windows[next]);
        selectedIndex = next;
    }

    onWindowsChanged: {
        const existingIndex = windows.findIndex(toplevel => windowAddress(toplevel) === selectedAddress);
        if (existingIndex >= 0)
            selectedIndex = existingIndex;
        else
            chooseIndex(selectedIndex);
        verifyMove();
    }

    Connections {
        target: overview.actionTarget
        ignoreUnknownSignals: true
        function onLastIpcObjectChanged() {
            overview.verifyWindowAction();
        }
    }

    Timer {
        // Only refresh the relevant compositor-owned state during a requested
        // action. Quickshell does not automatically update lastIpcObject for
        // floating/pinned changes; no idle/background polling is introduced.
        interval: 180
        repeat: true
        running: overview.actionPending
        onTriggered: Hyprland.refreshToplevels()
    }
    Timer {
        id: actionTimeout
        interval: 2100
        onTriggered: {
            if (!overview.actionPending)
                return;
            overview.verifyWindowAction();
            if (overview.actionPending) {
                overview.actionPending = false;
                overview.actionTarget = null;
                overview.actionGroupTarget = "";
                overview.statusText = "WINDOW ACTION NOT CONFIRMED";
                overviewFeedback.restart();
            }
        }
    }

    function verifyWindowAction(): void {
        if (!actionPending || !actionTarget)
            return;
        const info = actionTarget.lastIpcObject || {};
        const actual = actionKind === "float" ? !!info.floating : actionKind === "pin" ? !!info.pinned : actionKind === "joinGroup" ? WindowGroupTargets.joinedGroup(info, actionGroupTarget) : (info.grouped || []).length > 0;
        if (actual !== actionExpected)
            return;
        const completedKind = actionKind;
        actionPending = false;
        actionTarget = null;
        actionGroupTarget = "";
        actionTimeout.stop();
        statusText = completedKind === "joinGroup" ? "WINDOW JOINED TARGET GROUP · CONFIRMED" : completedKind === "group" ? (actionExpected ? "WINDOW GROUPED · CONFIRMED" : "GROUP REMOVED · CONFIRMED") : completedKind === "float" ? (actionExpected ? "FLOATING · CONFIRMED" : "TILED · CONFIRMED") : (actionExpected ? "PINNED · CONFIRMED" : "UNPINNED · CONFIRMED");
        overviewFeedback.restart();
    }

    Connections {
        target: overview.moveTarget
        ignoreUnknownSignals: true
        function onWorkspaceChanged() {
            overview.verifyMove();
        }
    }

    Timer {
        id: moveTimeout
        interval: 2500
        onTriggered: {
            if (!overview.movePending)
                return;
            overview.verifyMove();
            if (overview.movePending) {
                overview.movePending = false;
                overview.statusText = "MOVE NOT CONFIRMED · RETRY OR ESC CANCEL";
                overviewFeedback.restart();
            }
        }
    }

    Timer {
        id: overviewFeedback
        interval: 2300
        onTriggered: {
            if (!overview.movePending)
                overview.statusText = "";
        }
    }

    function verifyMove(): void {
        if (!movePending || !moveTarget || !moveTarget.workspace)
            return;
        if (moveTarget.workspace.id !== pendingWorkspace)
            return;
        movePending = false;
        moveMode = false;
        moveTarget = null;
        statusText = "MOVED · WORKSPACE " + pendingWorkspace;
        moveTimeout.stop();
        overviewFeedback.restart();
    }

    function startMove(index: int): void {
        const target = windows[index];
        if (!target || movePending)
            return;
        const addr = String((target.lastIpcObject || {}).address || "");
        if (!/^0x[0-9a-f]+$/i.test(addr)) {
            statusText = "WINDOW MOVE UNAVAILABLE · NO COMPOSITOR ADDRESS";
            overviewFeedback.restart();
            return;
        }
        chooseIndex(index);
        moveTarget = target;
        moveMode = true;
        destinationWorkspace = target.workspace ? Math.max(1, Math.min(10, target.workspace.id)) : focusedWorkspace;
        statusText = "MOVE WINDOW · CHOOSE DESTINATION";
    }

    function cancelMove(): void {
        if (movePending)
            return;
        moveMode = false;
        moveTarget = null;
        statusText = "";
    }

    function hoverDestination(item: var, x: real, y: real): int {
        const point = workspaceRow.mapFromItem(item, x, y);
        const tabsStart = allWorkspacesAction.width + workspaceRow.spacing;
        if (point.x < tabsStart || point.x > workspaceRow.width || point.y < 0 || point.y > workspaceRow.height)
            return 0;
        const section = (workspaceRow.width - tabsStart) / 10;
        const index = Math.max(0, Math.min(9, Math.floor((point.x - tabsStart) / Math.max(1, section))));
        return index + 1;
    }

    function toggleWindowState(kind: string): void {
        if (moveMode || movePending || actionPending || !chosenWindow || !["float", "pin", "group"].includes(kind))
            return;
        const addr = String((chosenWindow.lastIpcObject || {}).address || "");
        if (!/^0x[0-9a-f]+$/i.test(addr)) {
            statusText = "WINDOW ACTION UNAVAILABLE · NO COMPOSITOR ADDRESS";
            overviewFeedback.restart();
            return;
        }
        if (kind === "pin" && !chosenFloating) {
            statusText = "PINNING REQUIRES A FLOATING WINDOW";
            overviewFeedback.restart();
            return;
        }
        actionTarget = chosenWindow;
        actionKind = kind;
        actionExpected = kind === "float" ? !chosenFloating : kind === "pin" ? !chosenPinned : !chosenGrouped;
        actionPending = true;
        statusText = kind === "group" ? "UPDATING NATIVE WINDOW GROUP…" : kind === "float" ? "CHANGING WINDOW LAYOUT…" : "CHANGING PIN STATE…";
        if (kind === "group")
            Hyprland.dispatch('hl.dsp.group.toggle({ window = "address:' + addr + '" })');
        else
            Hyprland.dispatch('hl.dsp.window.' + kind + '({ action = "toggle", window = "address:' + addr + '" })');
        Qt.callLater(() => Hyprland.refreshToplevels());
        actionTimeout.restart();
    }

    function executeMove(workspace: int): void {
        if (!moveMode || !moveTarget || movePending || workspace < 1 || workspace > 10)
            return;
        const addr = String((moveTarget.lastIpcObject || {}).address || "");
        if (!/^0x[0-9a-f]+$/i.test(addr)) {
            cancelMove();
            statusText = "MOVE FAILED · WINDOW NO LONGER AVAILABLE";
            overviewFeedback.restart();
            return;
        }
        if (moveTarget.workspace && moveTarget.workspace.id === workspace) {
            moveMode = false;
            moveTarget = null;
            statusText = "ALREADY ON WORKSPACE " + workspace;
            overviewFeedback.restart();
            return;
        }
        pendingWorkspace = workspace;
        destinationWorkspace = workspace;
        statusText = "MOVING WINDOW · WORKSPACE " + workspace;
        movePending = true;
        Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + workspace + '", follow = false, window = "address:' + addr + '" })');
        verifyMove();
        if (movePending)
            moveTimeout.restart();
    }

    function show(): void {
        closeTimer.stop();
        open = true;
        closing = false;
        showAllWorkspaces = true;
        browsedWorkspace = Math.max(1, Math.min(10, focusedWorkspace));
        chooseIndex(Math.max(0, windows.findIndex(toplevel => toplevel.activated)));
        cancelMove();
        ruleEditorOpen = false;
        Hyprland.refreshToplevels();
        refreshWorkspaceLayouts();
        fetchRules();
        Qt.callLater(() => {
            if (open)
                keyboard.forceActiveFocus();
        });
    }
    function hide(): void {
        if (!open)
            return;

        // Preserve the Wayland surface until the longer spatial exit finishes.
        closing = motion.enabled;
        ruleEditorOpen = false;
        open = false;
        if (closing)
            closeTimer.restart();
    }
    function toggle(): void {
        if (open)
            hide();
        else
            show();
    }
    function focusWorkspace(id: int): void {
        if (id < 1 || id > 10)
            return;
        // Browse without switching the compositor workspace underneath this
        // layer. Only activating a window or an empty workspace changes focus.
        browsedWorkspace = id;
        showAllWorkspaces = false;
        chooseIndex(0);
        keyboard.forceActiveFocus();
    }
    function browseAllWorkspaces(): void {
        if (moveMode)
            return;
        showAllWorkspaces = true;
        chooseIndex(Math.max(0, windows.findIndex(toplevel => toplevel.activated)));
        keyboard.forceActiveFocus();
    }
    function activateSelection(): void {
        if (chosenWindow) {
            activateWindow(selectedIndex);
        } else if (!showAllWorkspaces) {
            hide();
            Hyprland.dispatch('hl.dsp.focus({ workspace = "' + browsedWorkspace + '" })');
        }
    }
    function activateWindow(index: int): void {
        const toplevel = windows[index];
        if (!toplevel)
            return;
        hide();
        if (toplevel.wayland)
            toplevel.wayland.activate();
    }

    Timer {
        id: closeTimer
        interval: overview.motion.spatialNormal + (overview.motion.enabled ? 24 : 0)
        onTriggered: overview.closing = false
    }

    Rectangle {
        anchors.fill: parent
        color: overview.theme.scrim
        opacity: 0 // Background dimming is compositor-owned in this benchmark.
        Behavior on opacity {
            NumberAnimation {
                duration: overview.motion.fast
                easing.type: overview.open ? overview.motion.enterType : overview.motion.exitType
                easing.bezierCurve: overview.open ? overview.motion.enterCurve : overview.motion.exitCurve
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: overview.hide()
        }
    }

    ShellSurface {
        id: card
        anchors.centerIn: parent
        width: Math.min(overview.width - 64, 1460)
        height: Math.min(overview.height - 64, overview.ruleEditorOpen ? 760 : overview.windows.length === 0 ? 500 : 330 + Math.min(3, Math.ceil(overview.windows.length / (overview.windows.length <= 4 ? 2 : 3))) * 350)
        theme: overview.theme
        motion: overview.motion
        surfaceLayer: ShellSurface.Pane
        cornerRadius: theme.radiusPanel
        clip: true
        scale: overview.open ? 1 : theme.panelClosedScale
        opacity: overview.open ? 1 : 0

        Behavior on scale {
            Anim {
                motion: overview.motion
                type: Anim.DefaultSpatial
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: overview.motion.fast
                easing.type: overview.open ? overview.motion.enterType : overview.motion.exitType
                easing.bezierCurve: overview.open ? overview.motion.enterCurve : overview.motion.exitCurve
            }
        }

        ColumnLayout {
            anchors {
                fill: parent
                margins: overview.theme.spacing4
            }
            spacing: overview.theme.spacing3

            RowLayout {
                Layout.fillWidth: true
                spacing: overview.theme.spacing3

                Column {
                    spacing: overview.theme.spacing1
                    Text {
                        text: "SPATIAL OVERVIEW"
                        color: overview.theme.commandColor
                        font.family: overview.runtime.fontSans
                        font.pixelSize: overview.theme.fontPanelEyebrow
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: overview.moveMode ? "Move window" : "Your workspaces"
                        color: overview.theme.textStrong
                        font.family: overview.runtime.fontSans
                        font.pixelSize: overview.theme.fontPanelTitle
                        font.weight: Font.DemiBold
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                Text {
                    text: overview.statusText.length > 0 ? overview.statusText : overview.scopeLabel.toUpperCase() + " · " + overview.windows.length + (overview.windows.length === 1 ? " WINDOW" : " WINDOWS")
                    color: overview.theme.textMuted
                    font.family: overview.runtime.fontSans
                    font.pixelSize: overview.theme.fontSize(11)
                }
            }

            Row {
                id: workspaceRow
                visible: !overview.ruleEditorOpen
                Layout.fillWidth: true
                spacing: overview.theme.spacing2

                ShellAction {
                    id: allWorkspacesAction
                    width: implicitWidth
                    height: Math.max(44, implicitHeight)
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    title: "All"
                    icon: "󰕰"
                    horizontalCompact: true
                    shortcut: overview.runtime.shellHint("OverviewPanel.all")
                    active: overview.showAllWorkspaces && !overview.moveMode
                    enabled: !overview.moveMode && !overview.movePending
                    onActivated: overview.browseAllWorkspaces()
                }
                Repeater {
                    model: 10
                    delegate: ShellAction {
                        required property int index
                        width: Math.max(1, (workspaceRow.width - allWorkspacesAction.width - workspaceRow.spacing * 10) / 10)
                        height: allWorkspacesAction.height
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        title: index === 9 ? "0" : String(index + 1)
                        quietAction: !active && !overview.allWindows.some(window => window.workspace.id === index + 1)
                        activeColor: overview.theme.choiceColor
                        active: overview.moveMode ? overview.destinationWorkspace === index + 1 : overview.showAllWorkspaces ? overview.focusedWorkspace === index + 1 : overview.browsedWorkspace === index + 1
                        enabled: !overview.movePending
                        onActivated: {
                            if (overview.moveMode)
                                overview.executeMove(index + 1);
                            else
                                overview.focusWorkspace(index + 1);
                        }
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: !overview.moveMode && !overview.ruleEditorOpen
                spacing: overview.theme.spacing2
                ShellText {
                    runtime: overview.runtime
                    theme: overview.theme
                    text: "Workspace " + overview.layoutWorkspace + " layout"
                    textRole: ShellText.Supporting
                }
                Repeater {
                    id: layoutChoices
                    model: overview.layoutOptions
                    delegate: ShellChoice {
                        required property int index
                        required property var modelData
                        Layout.preferredWidth: Math.max(150, implicitWidth)
                        height: Math.max(overview.theme.minActionTarget, implicitHeight)
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        choices: layoutChoices
                        choiceIndex: index
                        title: modelData.title
                        shortcut: overview.runtime.shellHint(modelData.action)
                        active: overview.currentWorkspaceLayout === modelData.value
                        enabled: !overview.layoutBusy && !overview.movePending && !overview.actionPending
                        onActivated: {
                            if (!active)
                                overview.updateWorkspaceLayout(modelData.value);
                        }
                    }
                }
                Item {
                    Layout.preferredWidth: Math.max(146, resetLayoutAction.implicitWidth)
                    Layout.preferredHeight: overview.theme.minActionTarget
                    ShellAction {
                        id: resetLayoutAction
                        width: implicitWidth
                        height: Math.max(overview.theme.minActionTarget, implicitHeight)
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        icon: DesktopIcons.actionGlyph("reset")
                        title: "Restore"
                        shortcut: overview.runtime.shellHint("OverviewPanel.layoutDefault")
                        enabled: !!overview.workspaceLayouts.overrides[String(overview.layoutWorkspace)] && !overview.layoutBusy && !overview.movePending && !overview.actionPending
                        onActivated: overview.updateWorkspaceLayout("default")
                    }
                }
                Item {
                    Layout.fillWidth: true
                }
            }

            RowLayout {
                Layout.fillWidth: true
                visible: !overview.ruleEditorOpen
                spacing: overview.theme.spacing3
                Text {
                    Layout.fillWidth: true
                    text: overview.movePending ? "WAITING FOR COMPOSITOR" : overview.moveMode ? "MOVE TARGET · " + (overview.moveTarget ? overview.moveTarget.title : "WINDOW") : overview.showAllWorkspaces ? "ALL DESKTOP WINDOWS" : "WORKSPACE " + overview.browsedWorkspace
                    color: overview.theme.commandColor
                    font.family: overview.runtime.fontSans
                    font.pixelSize: overview.theme.fontSubpanelEyebrow
                    font.letterSpacing: 0.6
                }
                KeyHintStrip {
                    Layout.preferredWidth: Math.min(650, Math.max(200, card.width * 0.56))
                    runtime: overview.runtime
                    theme: overview.theme
                    hints: overview.moveMode ? [
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.destination"),
                            label: "Destination"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.target"),
                            label: "Target"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.moveConfirm"),
                            label: "Move"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.moveCancel"),
                            label: "Cancel"
                        }
                    ] : [
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.workspace"),
                            label: "Workspace"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.navigate"),
                            label: "Navigate"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.move"),
                            label: "Move"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.open"),
                            label: "Open"
                        },
                        {
                            shortcut: overview.runtime.shellHint("OverviewPanel.close"),
                            label: "Close"
                        }
                    ]
                }
            }

            ColumnLayout {
                id: appRulesEditor
                visible: overview.ruleEditorOpen
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: overview.theme.spacing3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellText {
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        text: "APPLICATION RULES · " + overview.ruleClass
                        textRole: ShellText.Section
                        elide: Text.ElideRight
                    }
                    ShellAction {
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: "Back to Overview"
                        icon: "󰅌"
                        shortcut: overview.runtime.shellHint("OverviewPanel.appRules")
                        onActivated: overview.closeAppRules()
                    }
                }
                ShellText {
                    Layout.fillWidth: true
                    runtime: overview.runtime
                    theme: overview.theme
                    text: "Hyprland Lua rules affect all windows matching this exact application class. Nix rules remain separately declared; some placement rules apply when an application opens again."
                    textRole: ShellText.Supporting
                    wrapMode: Text.WordWrap
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellAction {
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: overview.classRule.float === undefined ? "Floating · Nix default" : overview.classRule.float ? "Always float" : "Always tile"
                        active: overview.classRule.float !== undefined
                        shortcut: overview.runtime.shellHint("OverviewPanel.ruleFloat")
                        enabled: overview.ruleClassValid && !overview.ruleProcess.running
                        onActivated: overview.updateAppRule("float", overview.classRule.float === undefined ? "true" : overview.classRule.float ? "false" : "default")
                    }
                    ShellAction {
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: overview.classRule.no_screen_share ? "Capture excluded" : "Capture · inherited policy"
                        active: overview.classRule.no_screen_share === true
                        shortcut: overview.runtime.shellHint("OverviewPanel.rulePrivate")
                        enabled: overview.ruleClassValid && !overview.ruleProcess.running
                        onActivated: overview.updateAppRule("no_screen_share", overview.classRule.no_screen_share ? "default" : "true")
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellEditableAction {
                        id: ruleWorkspace
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        title: "Preferred workspace"
                        editShortcut: overview.runtime.shellHint("OverviewPanel.ruleWorkspace")
                        readbackText: "Workspace " + (overview.classRule.workspace || "Nix default")
                        value: Number(overview.classRule.workspace || overview.chosenWindow?.workspace?.id || 1)
                        minimum: 1
                        maximum: 10
                        wholeNumber: true
                        onValueCommitted: value => overview.updateAppRule("workspace", String(value))
                        onEditEnded: keyboard.forceActiveFocus()
                    }
                    ShellEditableAction {
                        id: ruleOpacity
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        title: "Window opacity"
                        editShortcut: overview.runtime.shellHint("OverviewPanel.ruleOpacity")
                        readbackText: "Opacity " + (overview.classRule.opacity ? Math.round(overview.classRule.opacity * 100) + "%" : "Nix default")
                        value: Math.round((overview.classRule.opacity || 1) * 100)
                        minimum: 10
                        maximum: 100
                        wholeNumber: true
                        unit: "%"
                        onValueCommitted: value => overview.updateAppRule("opacity", String(value / 100))
                        onEditEnded: keyboard.forceActiveFocus()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellEditableAction {
                        id: ruleWidth
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        title: "Floating window width"
                        readbackText: "Width " + (overview.ruleSizeWidth) + " px"
                        editShortcut: overview.runtime.shellHint("OverviewPanel.ruleSizeWidth")
                        value: overview.ruleSizeWidth
                        minimum: 128
                        maximum: 16384
                        wholeNumber: true
                        unit: " px"
                        onValueCommitted: value => overview.ruleSizeWidth = value
                        onEditEnded: keyboard.forceActiveFocus()
                    }
                    ShellEditableAction {
                        id: ruleHeight
                        Layout.fillWidth: true
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        title: "Floating window height"
                        readbackText: "Height " + (overview.ruleSizeHeight) + " px"
                        editShortcut: overview.runtime.shellHint("OverviewPanel.ruleSizeHeight")
                        value: overview.ruleSizeHeight
                        minimum: 128
                        maximum: 16384
                        wholeNumber: true
                        unit: " px"
                        onValueCommitted: value => overview.ruleSizeHeight = value
                        onEditEnded: keyboard.forceActiveFocus()
                    }
                    ShellAction {
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: "Apply size"
                        icon: DesktopIcons.actionGlyph("confirm")
                        shortcut: overview.runtime.shellHint("OverviewPanel.ruleSizeApply")
                        enabled: overview.ruleClassValid && !overview.ruleProcess.running
                        onActivated: overview.updateAppRule("size", overview.ruleSizeWidth + "x" + overview.ruleSizeHeight)
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellText {
                        runtime: overview.runtime
                        theme: overview.theme
                        text: "Preferred output"
                        textRole: ShellText.Supporting
                    }
                    ShellAction {
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: "Default"
                        active: overview.classRule.monitor === undefined
                        enabled: overview.ruleClassValid && !overview.ruleProcess.running
                        onActivated: overview.updateAppRule("monitor", "default")
                    }
                    Repeater {
                        model: Hyprland.monitors.values
                        delegate: ShellAction {
                            required property var modelData
                            runtime: overview.runtime
                            theme: overview.theme
                            motion: overview.motion
                            compact: true
                            horizontalCompact: true
                            title: modelData.name
                            active: overview.classRule.monitor === modelData.name
                            enabled: overview.ruleClassValid && !overview.ruleProcess.running
                            onActivated: overview.updateAppRule("monitor", modelData.name)
                        }
                    }
                }
                ShellText {
                    Layout.fillWidth: true
                    runtime: overview.runtime
                    theme: overview.theme
                    text: overview.ruleStatus + (Object.keys(overview.classRule).length ? " · Explicit: " + Object.keys(overview.classRule).join(", ") : " · No runtime overrides")
                    textRole: ShellText.Supporting
                    wrapMode: Text.WordWrap
                }
                Item {
                    Layout.fillHeight: true
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: overview.theme.spacing2
                    ShellAction {
                        runtime: overview.runtime
                        theme: overview.theme
                        motion: overview.motion
                        compact: true
                        horizontalCompact: true
                        title: "Restore Nix defaults for this app"
                        icon: DesktopIcons.actionGlyph("reset")
                        shortcut: overview.runtime.shellHint("OverviewPanel.ruleReset")
                        enabled: overview.ruleClassValid && !overview.ruleProcess.running && Object.keys(overview.classRule).length > 0
                        onActivated: overview.clearAppRules()
                    }
                    Item {
                        Layout.fillWidth: true
                    }
                }
            }

            GridView {
                id: windowsGrid
                visible: !overview.ruleEditorOpen
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 120
                clip: true
                model: overview.windows
                readonly property int columns: width < 850 ? 2 : Math.min(4, Math.max(2, Math.ceil(Math.sqrt(Math.max(1, overview.windows.length)))))
                cellWidth: Math.max(1, Math.floor(width / columns))
                cellHeight: Math.min(360, Math.max(205, Math.floor(cellWidth * 0.65)))
                currentIndex: overview.selectedIndex
                boundsBehavior: Flickable.StopAtBounds
                displaced: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: overview.motion.spatialFast
                        easing.type: overview.motion.spatialType
                        easing.bezierCurve: overview.motion.spatialCurve
                    }
                }
                delegate: OverviewWindow {
                    id: windowTile
                    required property var modelData
                    required property int index
                    width: windowsGrid.cellWidth - overview.theme.spacing2
                    height: windowsGrid.cellHeight - overview.theme.spacing2
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    toplevel: modelData
                    active: overview.open
                    selected: overview.moveMode ? overview.moveTarget === modelData : overview.selectedIndex === index
                    onActivated: {
                        if (overview.moveMode) {
                            overview.chooseIndex(index);
                            overview.startMove(index);
                        } else
                            overview.activateWindow(index);
                    }
                    onDragMoved: (x, y) => {
                        if (!overview.moveMode)
                            overview.startMove(index);
                        const destination = overview.hoverDestination(windowTile, x, y);
                        if (destination !== 0)
                            overview.destinationWorkspace = destination;
                    }
                    onDropped: (x, y) => {
                        const destination = overview.hoverDestination(windowTile, x, y);
                        if (destination !== 0)
                            overview.executeMove(destination);
                    }
                }
                onCurrentIndexChanged: {
                    if (currentIndex >= 0 && count > 0)
                        positionViewAtIndex(currentIndex, GridView.Contain);
                }

                Text {
                    anchors.centerIn: parent
                    visible: overview.windows.length === 0
                    text: overview.showAllWorkspaces ? "No open application windows" : "Workspace " + overview.browsedWorkspace + " is empty · " + overview.runtime.shellHint("OverviewPanel.open") + " to switch"
                    color: overview.theme.textMuted
                    font.family: overview.runtime.fontSans
                    font.pixelSize: overview.theme.fontSize(13)
                }
            }

            RowLayout {
                visible: !overview.ruleEditorOpen
                Layout.fillWidth: true
                Layout.preferredHeight: 43
                spacing: overview.theme.spacing3
                Text {
                    Layout.fillWidth: true
                    text: overview.chosenWindow ? (overview.chosenWindow.lastIpcObject.class || "WINDOW") + " · WS " + overview.chosenWindow.workspace.id + " · " + (overview.chosenFloating ? "FLOATING" : "TILED") + (overview.chosenPinned ? " · PINNED" : "") + (overview.chosenGrouped ? " · GROUPED" : "") : overview.scopeLabel
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: overview.theme.textMuted
                    font.family: overview.runtime.fontSans
                    font.pixelSize: overview.theme.fontSize(11)
                }
                ShellAction {
                    width: implicitWidth
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: overview.chosenFloating ? "Tile" : "Float"
                    icon: "󰉋"
                    shortcut: overview.runtime.shellHint("OverviewPanel.toggleFloating")
                    active: overview.chosenFloating
                    activeColor: theme.toggleColor
                    enabled: !!overview.chosenWindow && !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.toggleWindowState("float")
                }
                ShellAction {
                    visible: !!overview.leftGroupTarget
                    width: visible ? implicitWidth : 0
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: "Join left"
                    icon: "󰄱"
                    shortcut: overview.runtime.shellHint("OverviewPanel.joinGroupLeft")
                    enabled: !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.joinGroup("l")
                }
                ShellAction {
                    visible: !!overview.rightGroupTarget
                    width: visible ? implicitWidth : 0
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: "Join right"
                    icon: "󰄲"
                    shortcut: overview.runtime.shellHint("OverviewPanel.joinGroupRight")
                    enabled: !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.joinGroup("r")
                }
                ShellAction {
                    visible: overview.chosenGroupHasTabs
                    width: visible ? implicitWidth : 0
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: "Previous tab"
                    icon: "󰁍"
                    shortcut: overview.runtime.shellHint("OverviewPanel.groupPrevious")
                    enabled: !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.cycleGroup(false)
                }
                ShellAction {
                    visible: overview.chosenGroupHasTabs
                    width: visible ? implicitWidth : 0
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: "Next tab"
                    icon: "󰁔"
                    shortcut: overview.runtime.shellHint("OverviewPanel.groupNext")
                    enabled: !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.cycleGroup(true)
                }
                ShellAction {
                    width: implicitWidth
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: overview.chosenGrouped ? "Ungroup" : "Group"
                    icon: "󰕙"
                    shortcut: overview.runtime.shellHint("OverviewPanel.toggleGroup")
                    active: overview.chosenGrouped
                    activeColor: theme.choiceColor
                    enabled: !!overview.chosenWindow && !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.toggleWindowState("group")
                }
                ShellAction {
                    width: implicitWidth
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: "App rules"
                    icon: "󰍵"
                    shortcut: overview.runtime.shellHint("OverviewPanel.appRules")
                    enabled: !!overview.chosenWindow && !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.editAppRules()
                }
                ShellAction {
                    width: implicitWidth
                    height: implicitHeight
                    runtime: overview.runtime
                    theme: overview.theme
                    motion: overview.motion
                    compact: true
                    horizontalCompact: true
                    title: overview.chosenPinned ? "Unpin" : "Pin"
                    icon: "󰐃"
                    shortcut: overview.runtime.shellHint("OverviewPanel.togglePin")
                    active: overview.chosenPinned
                    activeColor: theme.toggleColor
                    enabled: !!overview.chosenWindow && overview.chosenFloating && !overview.moveMode && !overview.movePending && !overview.actionPending
                    onActivated: overview.toggleWindowState("pin")
                }
            }
        }
    }

    FocusScope {
        id: keyboard
        anchors.fill: parent
        focus: overview.open
        Keys.onPressed: event => {
            if (overview.ruleEditorOpen) {
                if (ruleWorkspace.editing || ruleOpacity.editing || ruleWidth.editing || ruleHeight.editing)
                    return;
                if (event.isAutoRepeat) {
                    event.accepted = true;
                    return;
                }
                const action = id => overview.runtime.shellMatchesHint(id, event.key, event.modifiers);
                if (event.key === overview.runtime.shellKeyCode("overview", "Escape") || action("OverviewPanel.appRules"))
                    overview.closeAppRules();
                else if (action("OverviewPanel.ruleFloat"))
                    overview.updateAppRule("float", overview.classRule.float === undefined ? "true" : overview.classRule.float ? "false" : "default");
                else if (action("OverviewPanel.rulePrivate"))
                    overview.updateAppRule("no_screen_share", overview.classRule.no_screen_share ? "default" : "true");
                else if (action("OverviewPanel.ruleWorkspace"))
                    ruleWorkspace.beginEdit();
                else if (action("OverviewPanel.ruleOpacity"))
                    ruleOpacity.beginEdit();
                else if (action("OverviewPanel.ruleSizeWidth"))
                    ruleWidth.beginEdit();
                else if (action("OverviewPanel.ruleSizeHeight"))
                    ruleHeight.beginEdit();
                else if (action("OverviewPanel.ruleSizeApply"))
                    overview.updateAppRule("size", overview.ruleSizeWidth + "x" + overview.ruleSizeHeight);
                else if (action("OverviewPanel.ruleReset"))
                    overview.clearAppRules();
                else {
                    return;
                }
                event.accepted = true;
                return;
            }
            if (overview.runtime.shellMatchesHint("OverviewPanel.appRules", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.editAppRules();
                event.accepted = true;
                return;
            }
            if (event.isAutoRepeat && event.key === overview.runtime.shellKeyCode("overview", "Escape")) {
                event.accepted = true;
                return;
            }
            if (event.key === overview.runtime.shellKeyCode("overview", "Escape")) {
                if (overview.moveMode)
                    overview.cancelMove();
                else
                    overview.hide();
            } else if (!overview.moveMode && overview.layoutOptions.some(option => overview.runtime.shellMatchesHint(option.action, event.key, event.modifiers))) {
                if (!event.isAutoRepeat) {
                    const choice = overview.layoutOptions.find(option => overview.runtime.shellMatchesHint(option.action, event.key, event.modifiers));
                    const button = layoutChoices.itemAt(overview.layoutOptions.indexOf(choice)) as ShellAction;
                    button?.trigger();
                }
            } else if (!overview.moveMode && overview.runtime.shellMatchesHint("OverviewPanel.layoutDefault", event.key, event.modifiers)) {
                if (!event.isAutoRepeat)
                    resetLayoutAction.trigger();
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.move", event.key, event.modifiers) && !overview.movePending) {
                if (!event.isAutoRepeat)
                    overview.startMove(overview.selectedIndex);
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.toggleFloating", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.toggleWindowState("float");
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.togglePin", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.toggleWindowState("pin");
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.toggleGroup", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.toggleWindowState("group");
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.joinGroupLeft", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.joinGroup("l");
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.joinGroupRight", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.joinGroup("r");
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.groupPrevious", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.cycleGroup(false);
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.groupNext", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.cycleGroup(true);
            } else if (event.key === overview.runtime.shellKeyCode("overview", "Return") || event.key === overview.runtime.shellKeyCode("overview", "Enter")) {
                if (!event.isAutoRepeat) {
                    if (overview.moveMode)
                        overview.executeMove(overview.destinationWorkspace);
                    else
                        overview.activateSelection();
                }
            } else if (overview.runtime.shellNumberIndex("overview", event.key, 9, event.modifiers) >= 0) {
                const workspace = overview.runtime.shellNumberIndex("overview", event.key, 9, event.modifiers) + 1;
                if (!event.isAutoRepeat) {
                    if (overview.moveMode)
                        overview.destinationWorkspace = workspace;
                    else
                        overview.focusWorkspace(workspace);
                }
            } else if (event.key === overview.runtime.shellKeyCode("overview", "0")) {
                if (!event.isAutoRepeat) {
                    if (overview.moveMode)
                        overview.destinationWorkspace = 10;
                    else
                        overview.focusWorkspace(10);
                }
            } else if (overview.runtime.shellMatchesHint("OverviewPanel.all", event.key, event.modifiers) && !overview.moveMode) {
                if (!event.isAutoRepeat)
                    overview.browseAllWorkspaces();
            } else if (overview.runtime.shellNavigates("overview", "left", event.key, "all", event.modifiers)) {
                if (overview.moveMode)
                    overview.destinationWorkspace = Math.max(1, overview.destinationWorkspace - 1);
                else
                    overview.chooseIndex(Math.max(0, overview.selectedIndex - 1));
            } else if (overview.runtime.shellNavigates("overview", "right", event.key, "all", event.modifiers)) {
                if (overview.moveMode)
                    overview.destinationWorkspace = Math.min(10, overview.destinationWorkspace + 1);
                else
                    overview.chooseIndex(Math.max(0, Math.min(overview.windows.length - 1, overview.selectedIndex + 1)));
            } else if (overview.runtime.shellNavigates("overview", "down", event.key, "all", event.modifiers)) {
                if (overview.moveMode)
                    overview.destinationWorkspace = Math.min(10, overview.destinationWorkspace + 3);
                else
                    overview.chooseIndex(Math.max(0, Math.min(overview.windows.length - 1, overview.selectedIndex + windowsGrid.columns)));
            } else if (overview.runtime.shellNavigates("overview", "up", event.key, "all", event.modifiers)) {
                if (overview.moveMode)
                    overview.destinationWorkspace = Math.max(1, overview.destinationWorkspace - 3);
                else
                    overview.chooseIndex(Math.max(0, overview.selectedIndex - windowsGrid.columns));
            } else {
                return;
            }
            event.accepted = true;
        }
    }
}
