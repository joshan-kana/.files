pragma ComponentBehavior: Bound
import QtQuick
import "NotificationPolicy.js" as Policy
import "DesktopIcons.js" as DesktopIcons

Item {
    id: panel
    required property NotificationState notificationState
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property int selectedIndex: 0
    property bool resetMode: false
    property string pendingResetKey: ""
    property string resetApplicationKey: ""
    readonly property var resetFields: selectedApp ? Policy.applicationFields().map(field => {
        const modified = notificationState.applicationFieldOverridden(selectedApp.key, field.key);
        return {
            key: field.key,
            title: field.title,
            readback: String(notificationState.applicationPreferences(selectedApp.key)[field.key]),
            modified,
            enabled: modified
        };
    }) : []
    onSelectedAppChanged: {
        if (resetMode && selectedApp?.key !== resetApplicationKey) {
            pendingResetKey = "";
            resetMode = false;
        }
    }
    onResetFieldsChanged: {
        if (resetMode && pendingResetKey.length > 0 && !resetFields.some(field => field.key === pendingResetKey && field.modified)) {
            pendingResetKey = "";
            resetMode = false;
        }
    }
    function restoreField(key: string): void {
        if (!selectedApp || !resetFields.some(field => field.key === key && field.enabled))
            return;
        pendingResetKey = key;
        notificationState.resetApplicationField(selectedApp.key, key);
    }
    function handleResetKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (!resetMode)
            return false;
        return resetList.handleKey(key, modifiers, autoRepeat);
    }
    readonly property bool editing: customSnoozeInput.editing
    readonly property string nestedBackLabel: resetMode ? "Back to application preferences" : editing ? "Exit snooze entry" : ""
    function cancelNested(): bool {
        if (resetMode) {
            resetMode = false;
            return true;
        }
        return customSnoozeInput.cancel();
    }
    readonly property var helpBindings: resetMode ? [...resetList.helpBindings,
        {
            key: runtime.shellHint("ResetList.close"),
            action: "Return to application preferences"
        }
    ] : []
    property int customSnoozeMinutes: 30
    readonly property var selectedApp: notificationState.managedApplications[selectedIndex] || null
    signal keyboardRequested

    function selectApplication(notification): void {
        resetMode = false;
        const key = notificationState.applicationKey(notification);
        const index = notificationState.managedApplications.findIndex(entry => entry.key === key);
        if (index >= 0) {
            selectedIndex = index;
            appList.positionViewAtIndex(index, ListView.Contain);
        }
    }

    function editSnooze(): void {
        if (selectedApp)
            customSnoozeInput.beginEdit();
    }

    function move(delta: int): void {
        selectedIndex = Math.max(0, Math.min(notificationState.managedApplications.length - 1, selectedIndex + delta));
        appList.positionViewAtIndex(selectedIndex, ListView.Contain);
    }

    function toggle(field: string): void {
        if (!selectedApp)
            return;
        const value = notificationState.applicationPreferences(selectedApp.key)[field];
        notificationState.setApplicationPreference(selectedApp.key, field, ["popups", "history"].includes(field) ? value === false : value !== true);
    }

    function snooze(minutes: int): void {
        if (!selectedApp || (minutes === 60 && notificationState.applicationSnoozeRemaining(selectedApp.key) > 0))
            return;
        notificationState.snoozeApplication(selectedApp.key, minutes === 15 && notificationState.applicationSnoozeRemaining(selectedApp.key) > 0 ? 0 : minutes);
    }

    function reset(): void {
        if (selectedApp)
            notificationState.resetApplicationPreferences(selectedApp.key);
    }

    ShellText {
        anchors.centerIn: parent
        visible: panel.notificationState.managedApplications.length === 0
        runtime: panel.runtime
        theme: panel.theme
        text: "No application preferences"
        color: panel.theme.textMuted
    }

    ShellSurface {
        id: snoozeEditor
        width: parent.width
        height: snoozeControls.implicitHeight + panel.theme.spacing2 * 2
        theme: panel.theme
        motion: panel.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: panel.theme.radiusMedium
        fillColor: panel.theme.groupBase
        Row {
            id: snoozeControls
            width: parent.width - panel.theme.spacing3 * 2
            anchors.centerIn: parent
            spacing: panel.theme.spacing2
            ShellText {
                width: Math.max(1, parent.width - customSnoozeInput.width - restoreFieldsAction.width - parent.spacing * 2)
                anchors.verticalCenter: parent.verticalCenter
                runtime: panel.runtime
                theme: panel.theme
                text: panel.selectedApp ? (panel.resetMode ? "Restore preferences · " : "Custom snooze · ") + panel.selectedApp.name : "Select an application"
                textRole: ShellText.Action
                wrapMode: Text.WordWrap
            }
            ShellNumericInput {
                id: customSnoozeInput
                width: visible ? Math.max(panel.theme.fontSize(165), implicitWidth) : 0
                visible: !panel.resetMode
                anchors.verticalCenter: parent.verticalCenter
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                title: "Custom snooze duration"
                value: panel.customSnoozeMinutes
                minimum: 1
                maximum: 1440
                wholeNumber: true
                inlineReadback: true
                readbackText: panel.customSnoozeMinutes + " min"
                editShortcut: panel.runtime.shellHint("NotificationCard.snoozeCustom")
                enabled: !!panel.selectedApp
                onValueCommitted: minutes => {
                    if (panel.selectedApp) {
                        panel.customSnoozeMinutes = minutes;
                        panel.notificationState.snoozeApplication(panel.selectedApp.key, minutes);
                    }
                }
                onEditEnded: panel.keyboardRequested()
            }
            ShellUtilityAction {
                id: restoreFieldsAction
                width: implicitWidth
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph(panel.resetMode ? "cancel" : "restoreList")
                title: panel.resetMode ? "Back" : "Restore…"
                Accessible.name: panel.resetMode ? "Return to settings" : "Restore individual settings"
                shortcut: panel.runtime.shellHint(panel.resetMode ? "ResetList.close" : "ResetList.open")
                enabled: panel.resetMode || resetList.canRestore
                onActivated: {
                    panel.resetApplicationKey = panel.selectedApp?.key || "";
                    panel.resetMode = !panel.resetMode;
                }
            }
        }
    }
    Flickable {
        id: restoreScroller
        anchors {
            top: snoozeEditor.bottom
            bottom: parent.bottom
            left: parent.left
            right: parent.right
            topMargin: panel.theme.spacing2
        }
        opacity: panel.resetMode ? 1 : 0
        visible: panel.resetMode || opacity > 0.01
        enabled: panel.resetMode
        z: panel.resetMode ? 1 : 0
        Behavior on opacity {
            NumberAnimation {
                duration: panel.motion.contentFade
                easing.type: panel.resetMode ? panel.motion.enterType : panel.motion.exitType
                easing.bezierCurve: panel.resetMode ? panel.motion.enterCurve : panel.motion.exitCurve
            }
        }
        clip: true
        contentHeight: resetList.implicitHeight
        ResetList {
            id: resetList
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            active: panel.resetMode
            fields: panel.resetFields
            onRestoreRequested: key => panel.restoreField(key)
            onRevealSelection: (top, bottom) => {
                const margin = panel.theme.spacing3;
                const limit = Math.max(0, restoreScroller.contentHeight - restoreScroller.height);
                const next = bottom + margin > restoreScroller.contentY + restoreScroller.height ? bottom + margin - restoreScroller.height : top - margin < restoreScroller.contentY ? top - margin : restoreScroller.contentY;
                restoreScroller.contentY = Math.max(0, Math.min(limit, next));
            }
            onCloseRequested: panel.resetMode = false
        }
    }

    ListView {
        id: appList
        opacity: panel.resetMode ? 0 : 1
        visible: !panel.resetMode || opacity > 0.01
        enabled: !panel.resetMode
        z: panel.resetMode ? 0 : 1
        Behavior on opacity {
            NumberAnimation {
                duration: panel.motion.contentFade
                easing.type: panel.resetMode ? panel.motion.exitType : panel.motion.enterType
                easing.bezierCurve: panel.resetMode ? panel.motion.exitCurve : panel.motion.enterCurve
            }
        }
        anchors {
            top: snoozeEditor.bottom
            bottom: parent.bottom
            left: parent.left
            right: parent.right
            topMargin: panel.theme.spacing2
        }
        clip: true
        spacing: panel.theme.spacing2
        currentIndex: panel.selectedIndex
        model: panel.notificationState.managedApplications
        boundsBehavior: Flickable.StopAtBounds

        delegate: ShellSurface {
            id: entry
            required property int index
            required property var modelData
            readonly property var prefs: panel.notificationState.applicationPreferences(modelData.key)
            width: appList.width
            height: content.implicitHeight + panel.theme.spacing3 * 2
            theme: panel.theme
            motion: panel.motion
            surfaceLayer: ShellSurface.Control
            cornerRadius: panel.theme.radiusMedium
            outlined: index === panel.selectedIndex
            borderColor: index === panel.selectedIndex ? panel.theme.focusColor : "transparent"

            Column {
                id: content
                width: parent.width - panel.theme.spacing3 * 2
                anchors.centerIn: parent
                spacing: panel.theme.spacing2
                ShellText {
                    runtime: panel.runtime
                    theme: panel.theme
                    text: entry.modelData.name
                    textRole: ShellText.Section
                    width: parent.width
                    wrapMode: Text.WordWrap
                }
                ShellText {
                    visible: panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) > 0
                    runtime: panel.runtime
                    theme: panel.theme
                    text: "Snoozed · " + panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) + " min left"
                    color: panel.theme.textMuted
                }
                Flow {
                    width: parent.width
                    spacing: panel.theme.spacing2
                    Repeater {
                        model: Policy.applicationFields()
                        delegate: Row {
                            id: fieldPair
                            required property var modelData
                            spacing: panel.theme.spacing1
                            ShellAction {
                                id: fieldAction
                                width: implicitWidth
                                height: Math.max(40, implicitHeight)
                                runtime: panel.runtime
                                theme: panel.theme
                                motion: panel.motion
                                compact: true
                                horizontalCompact: true
                                switchControl: true
                                title: fieldPair.modelData.title
                                active: fieldPair.modelData.inverted ? entry.prefs[fieldPair.modelData.key] !== false : entry.prefs[fieldPair.modelData.key] === true
                                shortcut: entry.index === panel.selectedIndex ? panel.runtime.shellHint(fieldPair.modelData.action) : ""
                                onActivated: {
                                    panel.selectedIndex = entry.index;
                                    panel.notificationState.setApplicationPreference(entry.modelData.key, fieldPair.modelData.key, !active);
                                }
                            }
                        }
                    }
                    ShellAction {
                        width: implicitWidth
                        height: Math.max(40, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        title: panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) > 0 ? "Resume alerts" : "Snooze 15m"
                        icon: panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) > 0 ? "󰐊" : "󰏤"
                        readback: panel.theme.showActionNames || panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) > 0 ? "" : "15m"
                        shortcut: entry.index === panel.selectedIndex ? panel.runtime.shellHint("NotificationCard.snoozeShort") : ""
                        onActivated: {
                            panel.selectedIndex = entry.index;
                            panel.notificationState.snoozeApplication(entry.modelData.key, panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) > 0 ? 0 : 15);
                        }
                    }
                    ShellAction {
                        enabled: panel.notificationState.applicationSnoozeRemaining(entry.modelData.key) === 0
                        width: implicitWidth
                        height: Math.max(40, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        title: "Snooze 1h"
                        icon: "󰏤"
                        readback: panel.theme.showActionNames ? "" : "1h"
                        shortcut: entry.index === panel.selectedIndex ? panel.runtime.shellHint("NotificationCard.snoozeHour") : ""
                        onActivated: {
                            panel.selectedIndex = entry.index;
                            panel.notificationState.snoozeApplication(entry.modelData.key, 60);
                        }
                    }
                    ShellAction {
                        width: implicitWidth
                        height: Math.max(40, implicitHeight)
                        runtime: panel.runtime
                        theme: panel.theme
                        motion: panel.motion
                        compact: true
                        horizontalCompact: true
                        title: "Reset"
                        icon: DesktopIcons.actionGlyph("reset")
                        enabled: panel.notificationState.applicationCanReset(entry.modelData.key)
                        shortcut: entry.index === panel.selectedIndex ? panel.runtime.shellHint("NotificationCard.defaults") : ""
                        onActivated: {
                            panel.selectedIndex = entry.index;
                            panel.notificationState.resetApplicationPreferences(entry.modelData.key);
                        }
                    }
                }
            }
        }
    }
}
