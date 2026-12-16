pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons
import Quickshell.Io
import "FeedbackSemantics.js" as FeedbackSemantics

Item {
    id: content
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property SystemState system
    required property KeyboardState keyboard
    required property BrightnessState brightness
    required property RecordingState recording
    property string modeName: "Normal"
    signal refreshRequested

    property bool permissionsOpen: false
    onVisibleChanged: if (!visible && permissionsOpen)
        togglePermissions()
    property var grants: []
    property bool canRevoke: false
    property int selectedGrantIndex: 0
    property alias pendingRevoke: internalRevokeConfirmation.pending
    property ConfirmationState revokeConfirmation: ConfirmationState {
        id: internalRevokeConfirmation
        onExpired: content.permissionStatus = "Permission revocation confirmation expired"
    }
    property string permissionStatus: ""
    // Native permission writes outlive the view, and their result must survive
    // a return to the panel without being overwritten by a passive refresh.
    property string operationStatus: ""
    readonly property var selectedGrant: selectedGrantIndex >= 0 && selectedGrantIndex < grants.length ? grants[selectedGrantIndex] : null
    readonly property string grantIdentity: selectedGrant ? [selectedGrant.table, selectedGrant.resource, selectedGrant.app].join(":") : ""
    property StdioCollector permissionOutput: StdioCollector {}
    property StdioCollector permissionError: StdioCollector {}
    property Process permissionQuery: Process {
        stdout: content.permissionOutput
        stderr: content.permissionError
        onExited: (code, status) => {
            if (!content.permissionsOpen)
                return;
            try {
                const response = code === 0 ? JSON.parse(content.permissionOutput.text) : null;
                content.grants = Array.isArray(response?.entries) ? response.entries.slice(0, 128) : [];
                content.canRevoke = !!response?.canRevoke;
                content.permissionStatus = response ? content.grants.length + " stored portal application grants" : "Portal Permission Store unavailable";
            } catch (_) {
                content.grants = [];
                content.permissionStatus = "Portal permissions unavailable";
            }
        }
    }
    property Process revokeProcess: Process {
        stderr: content.permissionError
        onExited: (code, status) => {
            content.operationStatus = code === 0 ? "Grant revoked" : "Revocation failed · grant may still exist";
            content.revokeConfirmation.cancel();
            if (content.permissionsOpen)
                content.refreshPermissions();
        }
    }
    function refreshPermissions(): void {
        if (permissionsOpen && !permissionQuery.running && !revokeProcess.running && runtime.portalPermissions)
            permissionQuery.exec([runtime.portalPermissions, "list"]);
    }
    function togglePermissions(): void {
        permissionsOpen = !permissionsOpen;
        revokeConfirmation.cancel();
        if (permissionsOpen)
            refreshPermissions();
        else {
            grants = [];
            permissionStatus = "";
            canRevoke = false;
        }
    }
    function moveGrant(delta: int): void {
        if (!permissionsOpen || !grants.length)
            return;
        selectedGrantIndex = Math.max(0, Math.min(grants.length - 1, selectedGrantIndex + delta));
        revokeConfirmation.cancel();
    }
    function requestRevoke(): void {
        if (!permissionsOpen || !selectedGrant || !canRevoke || revokeProcess.running || pendingRevoke.length > 0)
            return;
        operationStatus = "";
        revokeConfirmation.request(grantIdentity);
        permissionStatus = "Confirm revocation for " + selectedGrant.app + " · " + selectedGrant.table;
    }
    function confirmRevoke(): void {
        if (!permissionsOpen || !selectedGrant || !canRevoke || revokeProcess.running || !revokeConfirmation.confirm(grantIdentity))
            return;
        revokeProcess.exec([runtime.portalPermissions, "revoke", selectedGrant.table, selectedGrant.resource, selectedGrant.app]);
        permissionStatus = "Revoking permission…";
    }
    function cancelRevoke(): void {
        revokeConfirmation.cancel();
        permissionStatus = grants.length + " stored portal grants";
    }
    readonly property var helpBindings: pendingRevoke.length > 0 ? [
        {
            key: runtime.shellHint("StatusContent.confirmRevoke"),
            action: "Confirm permission revocation"
        },
        {
            key: runtime.shellHint("StatusContent.cancelRevoke"),
            action: "Cancel revocation"
        }
    ] : [
        {
            key: runtime.shellHint("StatusContent.permissions"),
            action: "Toggle permission details"
        },
        {
            key: runtime.shellHint("StatusContent.revoke"),
            action: "Revoke selected permission",
            visible: permissionsOpen && canRevoke && selectedGrant !== null && !revokeProcess.running
        },
        {
            key: runtime.shellHint("StatusContent.refresh"),
            action: "Refresh system status"
        },
        {
            key: runtime.shellHint("StatusContent.copy"),
            action: "Copy system status"
        }
    ].filter(entry => entry.visible !== false)
    readonly property string nestedBackLabel: pendingRevoke.length > 0 ? "Cancel revocation" : permissionsOpen ? "Back to system status" : ""
    function cancelNested(): bool {
        if (pendingRevoke.length > 0) {
            cancelRevoke();
            return true;
        }
        if (permissionsOpen) {
            togglePermissions();
            return true;
        }
        return false;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        const matches = action => runtime.shellMatchesHint(action, key, modifiers);
        const back = key === runtime.shellKeyCode("controls", "Backspace");
        if (pendingRevoke.length > 0) {
            if (!autoRepeat && matches("StatusContent.confirmRevoke"))
                confirmRevoke();
            else if (!autoRepeat && (matches("StatusContent.cancelRevoke") || back))
                cancelNested();
            return true;
        }
        if (matches("StatusContent.permissions")) {
            if (!autoRepeat)
                togglePermissions();
        } else if (permissionsOpen && matches("StatusContent.revoke")) {
            if (!autoRepeat)
                requestRevoke();
        } else if (permissionsOpen && runtime.shellNavigates("controls", "down", key, "all", modifiers)) {
            if (!autoRepeat)
                moveGrant(1);
        } else if (permissionsOpen && runtime.shellNavigates("controls", "up", key, "all", modifiers)) {
            if (!autoRepeat)
                moveGrant(-1);
        } else if (back && permissionsOpen) {
            if (!autoRepeat)
                cancelNested();
        } else if (matches("StatusContent.copy")) {
            if (!autoRepeat)
                triggerCopy();
        } else if (matches("StatusContent.refresh")) {
            if (!autoRepeat)
                triggerRefresh();
        } else {
            return false;
        }
        return true;
    }

    readonly property var statusEntries: [
        {
            label: "Caps Lock",
            glyph: FeedbackSemantics.symbol("keyboard", false, 0, content.keyboard.stale ? "unknown" : content.keyboard.capsState),
            value: content.keyboard.stale ? "Stale" : content.keyboard.description(content.keyboard.capsState)
        },
        {
            label: "Num Lock",
            glyph: FeedbackSemantics.symbol("keyboard", false, 0, content.keyboard.stale ? "unknown" : content.keyboard.numState),
            value: content.keyboard.stale ? "Stale" : content.keyboard.description(content.keyboard.numState)
        },
        {
            label: "Keyboard layout",
            glyph: "󰌌",
            value: content.keyboard.stale ? "Stale" : content.keyboard.layoutName
        },
        {
            label: "Microphone",
            glyph: content.system.microphoneAvailable ? FeedbackSemantics.symbol("microphone", content.system.microphoneMuted, content.system.microphoneVolumePercent, "") : "󰀨",
            value: content.system.microphoneAvailable ? content.system.microphoneMuted ? "Muted" : content.system.microphoneVolumePercent + "%" : "Unavailable"
        },
        {
            label: "Output",
            glyph: content.system.audioAvailable ? FeedbackSemantics.symbol("volume", content.system.muted, content.system.volumePercent, "") : "󰀨",
            value: content.system.audioAvailable ? content.system.muted ? "Muted" : content.system.volumePercent + "%" : "Unavailable"
        },
        {
            label: "Screen capture",
            glyph: "󰍹",
            value: content.system.screenShareDescription
        },
        {
            label: "Input capture",
            glyph: "󰍬",
            value: content.system.captureDescription
        },
        {
            label: "Camera",
            glyph: "󰄀",
            value: content.system.cameraDescription
        },
        {
            label: "Peripherals",
            glyph: "󰘚",
            value: content.system.peripheralBatteries.length ? content.system.peripheralBatteries.map(device => device.name + " " + device.percent + "%").join(" · ") : "No peripheral battery reports"
        },
        {
            label: "Brightness",
            glyph: "󰃟",
            value: content.brightness.supported ? content.brightness.percent + "%" : "Unavailable"
        },
        {
            label: "Interaction",
            glyph: "󰍉",
            value: content.modeName
        },
        {
            label: "Shell recording",
            glyph: FeedbackSemantics.symbol("recording", false, 0, ""),
            value: content.recording.capturing ? "Recording" : content.recording.finalising ? "Finalising" : "Inactive"
        }
    ]
    property bool copied: false
    function triggerCopy(): void {
        copyAction.trigger();
    }
    function triggerRefresh(): void {
        if (permissionsOpen)
            refreshPermissions();
        else
            refreshAction.trigger();
    }
    function copyStatus(): void {
        if (!runtime.copyText)
            return;
        if (!copyProcess.running)
            copyProcess.exec([runtime.copyText, statusEntries.map(entry => entry.label + ": " + entry.value).join("\n")]);
    }
    Process {
        id: copyProcess
        onExited: (code, status) => {
            content.copied = code === 0;
            copyFeedback.restart();
        }
    }
    Timer {
        id: copyFeedback
        interval: 1800
        onTriggered: content.copied = false
    }

    implicitWidth: Math.max(340, theme.compactDetailWidth)
    implicitHeight: heading.implicitHeight + (permissionsOpen ? permissionSection.implicitHeight : stateGrid.implicitHeight) + theme.spacing4 * 3 + theme.spacing2 * 2

    Column {
        anchors {
            fill: parent
            margins: content.theme.spacing4
        }
        spacing: content.theme.spacing4

        DetailHero {
            id: heading
            width: parent.width
            runtime: content.runtime
            theme: content.theme
            motion: content.motion
            glyph: DesktopIcons.glyphFor("status")
            glyphFont: "Symbols Nerd Font"
            glyphColor: content.theme.roleColor(content.theme.capabilityRole("status"))
            title: "System status"
            detail: content.keyboard.pending ? "Reading keyboard state…" : content.keyboard.stale ? "Keyboard state unavailable or stale" : content.keyboard.deviceName + " · Current device and interaction state"
            actions: [
                ShellUtilityAction {
                    id: copyAction
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    shortcut: content.runtime.shellHint("StatusContent.copy")
                    icon: content.copied ? "󰄬" : "󰆏"
                    title: content.copied ? "Copied" : "Copy status"
                    enabled: content.pendingRevoke.length === 0 && !!content.runtime.copyText
                    onActivated: content.copyStatus()
                },
                ShellUtilityAction {
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    shortcut: content.runtime.shellHint("StatusContent.permissions")
                    icon: "󰒃"
                    title: content.permissionsOpen ? "Status" : "Portal permissions"
                    enabled: content.pendingRevoke.length === 0
                    onActivated: content.togglePermissions()
                },
                ShellUtilityAction {
                    id: refreshAction
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    shortcut: content.runtime.shellHint("StatusContent.refresh")
                    icon: DesktopIcons.actionGlyph("refresh")
                    title: "Refresh current status"
                    enabled: content.pendingRevoke.length === 0
                    onActivated: content.refreshRequested()
                }
            ]
        }

        ShellSurface {
            visible: !content.permissionsOpen
            width: parent.width
            height: stateGrid.implicitHeight + content.theme.spacing2 * 2
            theme: content.theme
            motion: content.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: content.theme.radiusMedium
            Grid {
                id: stateGrid
                width: parent.width - content.theme.spacing2 * 2
                anchors.centerIn: parent
                columns: width > 430 ? 2 : 1
                columnSpacing: content.theme.spacing2
                rowSpacing: content.theme.spacing2
                readonly property real tileWidth: (width - (columns - 1) * columnSpacing) / columns
                Repeater {
                    model: content.statusEntries
                    delegate: ShellSurface {
                        id: statusTile
                        required property var modelData
                        width: stateGrid.tileWidth
                        height: Math.max(content.theme.fontSize(38), statusText.implicitHeight + content.theme.spacing2 * 2)
                        theme: content.theme
                        motion: content.motion
                        surfaceLayer: ShellSurface.Group
                        cornerRadius: content.theme.radiusSmall
                        fillColor: "transparent"
                        borderWidth: 0
                        Accessible.role: Accessible.StaticText
                        Accessible.name: statusTile.modelData.label + ": " + statusTile.modelData.value
                        Row {
                            anchors.centerIn: parent
                            width: parent.width - content.theme.spacing3 * 2
                            spacing: content.theme.spacing2
                            Text {
                                text: statusTile.modelData.glyph
                                width: content.theme.fontSize(23)
                                font.family: "Symbols Nerd Font"
                                font.pixelSize: content.theme.fontSize(19)
                                color: content.theme.readableRoleColor(["Unavailable", "Stale"].includes(statusTile.modelData.value) ? "warning" : statusTile.modelData.value === "Recording" ? "critical" : statusTile.modelData.label === "Brightness" ? "daylight" : statusTile.modelData.label === "Output" || statusTile.modelData.label === "Microphone" ? "audio" : "connectivity")
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Column {
                                id: statusText
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - content.theme.fontSize(23) - parent.spacing
                                spacing: content.theme.spacing1
                                Text {
                                    width: parent.width
                                    text: statusTile.modelData.label
                                    color: content.theme.textMuted
                                    font.family: content.runtime.fontSans
                                    font.pixelSize: content.theme.fontSupporting
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    width: parent.width
                                    text: statusTile.modelData.value
                                    color: content.theme.textStrong
                                    font.family: content.runtime.fontSans
                                    font.pixelSize: content.theme.fontAction
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }
        }

        ShellSection {
            id: permissionSection
            visible: content.permissionsOpen
            width: parent.width
            runtime: content.runtime
            theme: content.theme
            title: "Portal permissions"
            ShellText {
                runtime: content.runtime
                theme: content.theme
                width: parent.width
                text: "Stored application grants are not evidence of active camera, microphone or screen use."
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
            ShellText {
                runtime: content.runtime
                theme: content.theme
                width: parent.width
                text: content.operationStatus.length > 0 ? content.operationStatus : content.permissionQuery.running ? "Reading the session Permission Store…" : content.permissionStatus
                textRole: ShellText.Supporting
                wrapMode: Text.WordWrap
            }
            Repeater {
                model: content.grants
                delegate: ShellAction {
                    required property int index
                    required property var modelData
                    runtime: content.runtime
                    theme: content.theme
                    motion: content.motion
                    width: parent.width
                    height: Math.max(42, implicitHeight)
                    compact: true
                    horizontalCompact: true
                    title: modelData.app + " · " + modelData.table + "/" + modelData.resource + " · " + modelData.grants.join(", ")
                    active: index === content.selectedGrantIndex
                    enabled: content.pendingRevoke.length === 0 && !content.revokeProcess.running
                    onActivated: {
                        content.selectedGrantIndex = index;
                        content.revokeConfirmation.cancel();
                    }
                }
            }
            ShellAction {
                enabled: content.pendingRevoke.length === 0 && content.canRevoke && content.selectedGrant !== null && !content.revokeProcess.running
                runtime: content.runtime
                theme: content.theme
                motion: content.motion
                width: parent.width
                height: Math.max(42, implicitHeight)
                compact: true
                horizontalCompact: true
                title: "Revoke selected stored permission"
                icon: DesktopIcons.actionGlyph("delete")
                actionId: "StatusContent.revoke"
                onActivated: content.requestRevoke()
            }
            ShellAction {
                visible: content.pendingRevoke.length > 0
                runtime: content.runtime
                theme: content.theme
                motion: content.motion
                width: parent.width
                height: Math.max(42, implicitHeight)
                compact: true
                horizontalCompact: true
                title: "Confirm permission revocation"
                icon: DesktopIcons.actionGlyph("confirm")
                actionId: "StatusContent.confirmRevoke"
                onActivated: content.confirmRevoke()
            }
            ShellAction {
                visible: content.pendingRevoke.length > 0
                runtime: content.runtime
                theme: content.theme
                motion: content.motion
                width: parent.width
                height: Math.max(42, implicitHeight)
                compact: true
                horizontalCompact: true
                title: "Cancel revocation"
                icon: DesktopIcons.actionGlyph("cancel")
                actionId: "StatusContent.cancelRevoke"
                onActivated: content.cancelRevoke()
            }
        }
    }
}
