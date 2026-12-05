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
    property int customSnoozeMinutes: 30
    readonly property var selectedApp: notificationState.managedApplications[selectedIndex] || null
    signal keyboardRequested

    function selectApplication(notification): void {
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
                width: Math.max(1, parent.width - customSnoozeInput.width - parent.spacing)
                anchors.verticalCenter: parent.verticalCenter
                runtime: panel.runtime
                theme: panel.theme
                text: panel.selectedApp ? "Custom snooze · " + panel.selectedApp.name : "Select an application"
                textRole: ShellText.Action
                wrapMode: Text.WordWrap
            }
            ShellNumericInput {
                id: customSnoozeInput
                width: Math.max(panel.theme.fontSize(165), implicitWidth)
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
        }
    }

    ListView {
        id: appList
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
                            Item {
                                id: resetSlot
                                width: panel.theme.minActionTarget
                                height: fieldAction.height
                                ShellUtilityAction {
                                    anchors.centerIn: parent
                                    enabled: panel.notificationState.applicationFieldOverridden(entry.modelData.key, fieldPair.modelData.key)
                                    width: implicitWidth
                                    height: visible ? implicitHeight : 0
                                    runtime: panel.runtime
                                    theme: panel.theme
                                    motion: panel.motion
                                    icon: DesktopIcons.actionGlyph("reset")
                                    title: "Restore declared " + fieldPair.modelData.title.toLowerCase() + " for " + entry.modelData.name
                                    onActivated: panel.notificationState.resetApplicationField(entry.modelData.key, fieldPair.modelData.key)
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
