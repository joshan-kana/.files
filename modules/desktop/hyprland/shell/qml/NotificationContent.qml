pragma ComponentBehavior: Bound
import QtQuick
import "NotificationSemantics.js" as NotificationSemantics
import "NotificationPolicy.js" as Policy
import "DesktopIcons.js" as DesktopIcons

FocusScope {
    id: center

    required property NotificationState notificationState
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property bool engaged: false
    property bool replyEditing: false
    property var replyOwner: null
    property var replyDrafts: new Map()
    property bool restoringSelection: false
    property var selectedNotificationAnchor: null
    property int selectedIndex: 0
    property int selectedMemberIndex: 0
    property string expandedGroupKey: ""
    property bool policyOpen: false
    property bool appSettingsOpen: false
    property ConfirmationState clearConfirmation: ConfirmationState {
        id: internalClearConfirmation
    }
    readonly property bool clearConfirmPending: clearConfirmation.pending.length > 0
    readonly property string backActionLabel: clearConfirmPending ? "Cancel confirmation" : appSettingsOpen ? appSettings.nestedBackLabel || "Back to notifications" : replyEditing ? "Cancel reply" : policyOpen ? "Close notification policy" : expandedGroupKey.length > 0 ? "Collapse notification group" : "Close"
    // Use the actual action labels, not a second fixed Help vocabulary.
    readonly property var toolbarHelp: appSettingsOpen && appSettings.resetMode ? appSettings.helpBindings : [
        {
            action: markAllReadAction.title,
            key: markAllReadAction.shortcut,
            state: notificationState.unreadCount + " unread",
            description: "Mark all saved notifications as read.",
            available: markAllReadAction.enabled
        },
        {
            action: markAllUnreadAction.title,
            key: markAllUnreadAction.shortcut,
            state: notificationState.count + " total",
            description: "Mark all saved notifications as unread.",
            available: markAllUnreadAction.enabled
        },
        {
            action: silentAction.title,
            key: silentAction.shortcut,
            state: notificationState.silent ? "Silent" : "Allowed",
            description: "Mute noncritical notification popups."
        },
        {
            action: presentationAction.title,
            key: presentationAction.shortcut,
            state: notificationState.presentation ? "Enabled" : "Disabled"
        },
        {
            action: applicationSettingsAction.title,
            key: applicationSettingsAction.shortcut,
            description: "Edit notification settings for individual applications."
        },
        {
            action: historyAction.title,
            key: historyAction.shortcut,
            state: notificationState.historyEnabled ? "Enabled" : "Disabled",
            description: "Save incoming notifications in Activity."
        },
        {
            action: clearAllAction.title,
            key: clearAllAction.shortcut,
            description: "Requires confirmation before clearing saved notifications.",
            available: clearAllAction.enabled
        }
    ]

    readonly property var items: [...(notificationState.history || [])].reverse()
    // Group the single notification server's history by application and conversation.
    readonly property var groups: {
        const grouped = [];
        const byApp = new Map();
        for (const notification of items) {
            if (!notification)
                continue;
            const app = notification.appName || "SYSTEM";
            const key = NotificationSemantics.groupKey(notification);
            if (!byApp.has(key)) {
                const group = {
                    key: key,
                    name: app,
                    notifications: []
                };
                byApp.set(key, group);
                grouped.push(group);
            }
            byApp.get(key).notifications.push(notification);
        }
        return grouped;
    }

    readonly property var rows: NotificationSemantics.presentationRows(groups, expandedGroupKey)
    readonly property int selectedRowIndex: {
        const group = selectedGroup();
        const member = group && group.key === expandedGroupKey ? selectedMemberIndex : 0;
        return rows.findIndex(row => row.groupIndex === selectedIndex && row.memberIndex === member);
    }

    signal closeRequested
    implicitWidth: 620
    implicitHeight: header.implicitHeight + footer.implicitHeight + theme.spacing4 + theme.spacing2 + (appSettingsOpen ? theme.fontSize(360) : groups.length === 0 ? emptyState.implicitHeight : Math.min(theme.fontSize(510), Math.max(theme.fontSize(80), list.contentHeight)))
    // ListView publishes contentHeight after polishing its delegates. Resolve
    // the hub's destination from their own measured target geometry instead,
    // so the final list-size correction cannot snap the hub after its morph.
    readonly property real listDestinationContentHeight: {
        let total = 0;
        for (let index = 0; index < list.count; index++) {
            const row = list.itemAtIndex(index);
            if (!row)
                return list.contentHeight;
            total += row.layoutDestinationHeight + (index > 0 ? list.spacing : 0);
        }
        return total;
    }
    readonly property real layoutDestinationHeight: header.implicitHeight - actions.height + actions.implicitHeight + footer.implicitHeight + theme.spacing4 + theme.spacing2 + (appSettingsOpen ? theme.fontSize(360) : groups.length === 0 ? emptyState.implicitHeight : Math.min(theme.fontSize(510), Math.max(theme.fontSize(80), listDestinationContentHeight)))
    readonly property bool pageNavigationUseful: !appSettingsOpen && !replyEditing && !policyOpen && groups.length > 1
    focus: engaged

    function focusRequested(): void {
        if (!notificationState.focusRecordId)
            return;
        const selected = items.find(item => notificationState.recordKey(item) === notificationState.focusRecordId);
        const match = NotificationSemantics.findNotification(groups, selected);
        if (!match)
            return;
        restoringSelection = true;
        selectedIndex = match.groupIndex;
        selectedMemberIndex = match.memberIndex;
        if (match.memberIndex > 0)
            expandedGroupKey = groups[match.groupIndex].key;
        selectedNotificationAnchor = selected;
        restoringSelection = false;
        Qt.callLater(ensureSelectedVisible);
        Qt.callLater(focusKeyboard);
    }

    readonly property int focusRequestSerial: notificationState.focusRequestSerial
    onFocusRequestSerialChanged: focusRequested()
    onEngagedChanged: {
        if (engaged) {
            focusRequested();
            Qt.callLater(focusKeyboard);
        } else {
            clearConfirmation.cancel();
            appSettingsOpen = false;
            replyEditing = false;
            replyOwner = null;
        }
    }

    onGroupsChanged: {
        if (!groups)
            return;
        const activeNotifications = new Set(items);
        for (const notification of replyDrafts.keys()) {
            if (!activeNotifications.has(notification))
                replyDrafts.delete(notification);
        }
        const preserved = NotificationSemantics.findNotification(groups, selectedNotificationAnchor);
        restoringSelection = true;
        selectedIndex = preserved ? preserved.groupIndex : Math.max(0, Math.min(selectedIndex, Math.max(0, groups.length - 1)));
        const group = selectedGroup();
        selectedMemberIndex = preserved ? preserved.memberIndex : group ? Math.max(0, Math.min(selectedMemberIndex, group.notifications.length - 1)) : 0;
        if (!groups.some(group => group.key === expandedGroupKey))
            expandedGroupKey = "";
        selectedNotificationAnchor = selectedNotification();
        restoringSelection = false;
        Qt.callLater(ensureSelectedVisible);
        // Recreated group delegates must recover the draft and keyboard focus
        // of the notification already being answered.
        if (engaged && replyOwner && NotificationSemantics.findNotification(groups, replyOwner)) {
            Qt.callLater(() => {
                if (engaged && replyOwner)
                    focusReply();
            });
        } else if (engaged && !replyEditing) {
            Qt.callLater(() => {
                if (!replyEditing)
                    focusKeyboard();
            });
        }
    }

    onSelectedIndexChanged: {
        policyOpen = false;
        rememberSelection();
    }

    function replyDraftFor(notification): string {
        return replyDrafts.get(notification) || "";
    }

    function storeReplyDraft(notification, draft: string): void {
        if (draft)
            replyDrafts.set(notification, draft);
        else
            replyDrafts.delete(notification);
    }

    function focusKeyboard(): void {
        if (engaged)
            keySink.forceActiveFocus();
    }
    function openCustomSnooze(notification): void {
        appSettingsOpen = true;
        appSettings.selectApplication(notification);
        Qt.callLater(() => appSettings.editSnooze());
    }

    function navigateBack(): void {
        if (clearConfirmation.pending) {
            clearConfirmation.cancel();
        } else if (appSettingsOpen) {
            if (!appSettings.cancelNested())
                appSettingsOpen = false;
        } else if (replyEditing) {
            replyOwner = null;
            replyEditing = false;
            focusKeyboard();
        } else if (policyOpen) {
            policyOpen = false;
            focusKeyboard();
        } else if (expandedGroupKey.length > 0) {
            expandedGroupKey = "";
            selectedMemberIndex = 0;
            focusKeyboard();
        } else {
            closeRequested();
        }
    }

    function selectedCard(): var {
        const item = list.itemAtIndex(selectedRowIndex);
        return item ? item.card : null;
    }

    function ensureSelectedVisible(): void {
        if (selectedRowIndex >= 0) {
            list.forceLayout();
            list.positionViewAtIndex(selectedRowIndex, ListView.Contain);
        }
    }

    onSelectedMemberIndexChanged: {
        policyOpen = false;
        rememberSelection();
        Qt.callLater(ensureSelectedVisible);
    }
    onExpandedGroupKeyChanged: {
        policyOpen = false;
        Qt.callLater(ensureSelectedVisible);
    }

    function rememberSelection(): void {
        if (!restoringSelection)
            selectedNotificationAnchor = selectedNotification();
    }

    function selectedGroup(): var {
        return groups && groups.length > 0 ? groups[Math.max(0, Math.min(selectedIndex, groups.length - 1))] : null;
    }

    function selectedNotification(): var {
        const group = selectedGroup();
        return group ? group.notifications[Math.max(0, Math.min(selectedMemberIndex, group.notifications.length - 1))] : null;
    }

    function selectGroup(delta: int): void {
        selectedIndex = Math.max(0, Math.min(groups.length - 1, selectedIndex + delta));
        selectedMemberIndex = 0;
        rememberSelection();
    }

    function navigate(delta: int): void {
        const group = selectedGroup();
        if (group && expandedGroupKey === group.key) {
            const nextMember = selectedMemberIndex + delta;
            if (nextMember >= 0 && nextMember < group.notifications.length) {
                selectedMemberIndex = nextMember;
                Qt.callLater(ensureSelectedVisible);
                return;
            }
        }
        selectGroup(delta);
    }

    function toggleExpanded(): void {
        const group = selectedGroup();
        if (group) {
            expandedGroupKey = expandedGroupKey === group.key ? "" : group.key;
            if (!expandedGroupKey)
                selectedMemberIndex = 0;
        }
    }

    function focusReply(): void {
        const notification = selectedNotification();
        const group = selectedGroup();
        if (!notification || !notification.hasInlineReply || !group)
            return;
        expandedGroupKey = group.key;
        Qt.callLater(() => {
            ensureSelectedVisible();
            const card = selectedCard();
            if (card && card.notification === notification)
                card.focusReply();
        });
    }

    function requestClearAll(): void {
        if (notificationState.count > 0 && !clearConfirmation.pending)
            clearConfirmation.request("all");
    }

    function confirmClearAll(): void {
        if (!clearConfirmation.confirm("all"))
            return;
        notificationState.clearAll();
        selectedIndex = 0;
        selectedMemberIndex = 0;
    }

    function dismissNotification(notification): void {
        notificationState.dismiss(notification);
        Qt.callLater(() => {
            selectedIndex = Math.max(0, Math.min(selectedIndex, Math.max(0, groups.length - 1)));
            const group = selectedGroup();
            selectedMemberIndex = group ? Math.min(selectedMemberIndex, group.notifications.length - 1) : 0;
            focusKeyboard();
        });
    }

    function dismissSelected(): void {
        const notification = selectedNotification();
        if (!notification)
            return;
        const card = selectedCard();
        if (card && card.notification === notification)
            card.dismissAnimated();
        else
            dismissNotification(notification);
    }

    Item {
        anchors.fill: parent

        Column {
            id: header
            width: parent.width
            spacing: center.theme.spacing1

            Column {
                id: titleBar
                width: parent.width
                spacing: center.theme.spacing3
                Column {
                    id: titleBlock
                    spacing: center.theme.spacing1
                    Text {
                        text: "Notifications"
                        color: center.theme.textStrong
                        font.family: center.runtime.fontSans
                        font.pixelSize: center.theme.fontSize(21)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        text: center.notificationState.count + " total · " + center.notificationState.unreadCount + " unread"
                        color: center.theme.textMuted
                        font.family: center.runtime.fontSans
                        font.pixelSize: center.theme.fontSize(10)
                    }
                }
                CenteredActionFlow {
                    id: actions
                    motion: center.motion
                    synchronizedLabels: true
                    showActionNames: center.theme.showActionNames
                    width: titleBar.width
                    fillWidth: true
                    spacing: center.theme.spacing2
                    ShellAction {
                        id: markAllReadAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        enabled: center.notificationState.unreadCount > 0
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: "󰄭"
                        title: "Mark all read"
                        shortcut: center.runtime.shellHint("NotificationContent.markAllRead")
                        iconHint: true
                        onActivated: center.notificationState.markAllRead()
                    }
                    ShellAction {
                        id: markAllUnreadAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        enabled: center.notificationState.count > center.notificationState.unreadCount
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: "󰄬"
                        title: "Mark all unread"
                        shortcut: center.runtime.shellHint("NotificationContent.markAllUnread")
                        iconHint: true
                        onActivated: center.notificationState.markAllUnread()
                    }
                    ShellAction {
                        id: silentAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        active: center.notificationState.silent
                        activeColor: center.theme.warning
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: center.notificationState.silent ? "󰂛" : "󰂚"
                        title: center.notificationState.silent ? "Resume alerts" : "Pause alerts"
                        shortcut: center.runtime.shellHint("NotificationContent.silent")
                        iconHint: true
                        onActivated: center.notificationState.toggleSilent()
                    }
                    ShellAction {
                        id: presentationAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        active: center.notificationState.presentation
                        activeColor: center.theme.warning
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: center.notificationState.presentation ? "󰍺" : "󰍹"
                        title: center.notificationState.presentation ? "Exit presentation mode" : "Presentation mode"
                        shortcut: center.runtime.shellHint("NotificationContent.presentation")
                        iconHint: true
                        onActivated: center.notificationState.togglePresentation()
                    }
                    ShellAction {
                        id: applicationSettingsAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        iconOnly: true
                        animateLayout: true
                        icon: "󰒓"
                        title: center.appSettingsOpen ? "Back to notifications" : "App notification settings"
                        shortcut: center.runtime.shellHint("NotificationContent.apps")
                        active: center.appSettingsOpen
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        onActivated: {
                            center.clearConfirmation.cancel();
                            center.appSettingsOpen = !center.appSettingsOpen;
                        }
                    }
                    ShellAction {
                        id: historyAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        active: center.notificationState.historyEnabled
                        activeColor: theme.toggleColor
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: center.notificationState.historyEnabled ? "󰋚" : "󰗨"
                        title: "Saved history"
                        Accessible.name: center.notificationState.historyEnabled ? "Disable saved history" : "Enable saved history"
                        shortcut: center.runtime.shellHint("NotificationContent.history")
                        iconHint: true
                        onActivated: center.notificationState.toggleHistory()
                    }
                    ShellAction {
                        id: clearAllAction
                        runtime: center.runtime
                        theme: center.theme
                        motion: center.motion
                        compact: true
                        enabled: center.notificationState.count > 0 && !center.clearConfirmation.pending
                        width: actions.actionWidth(this)
                        height: Math.max(center.theme.minActionTarget, implicitHeight)
                        iconOnly: true
                        animateLayout: true
                        icon: "󰆴"
                        title: "Clear all"
                        shortcut: center.runtime.shellHint("NotificationContent.clearAll")
                        iconHint: true
                        onActivated: center.requestClearAll()
                    }
                    Item {
                        id: clearConfirmationActions
                        visible: center.clearConfirmPending
                        implicitWidth: clearConfirmationRow.implicitWidth
                        implicitHeight: clearConfirmationRow.implicitHeight
                        width: actions.actionWidth(this)
                        height: actions.rowHeight(this)

                        Row {
                            id: clearConfirmationRow
                            anchors.centerIn: parent
                            spacing: center.theme.spacing2

                            ShellAction {
                                width: implicitWidth
                                height: Math.max(center.theme.minActionTarget, implicitHeight)
                                runtime: center.runtime
                                theme: center.theme
                                motion: center.motion
                                compact: true
                                horizontalCompact: true
                                iconOnly: true
                                icon: DesktopIcons.actionGlyph("confirm")
                                title: "Confirm clear"
                                actionId: "NotificationContent.confirmClear"
                                onActivated: center.confirmClearAll()
                            }
                            ShellAction {
                                width: implicitWidth
                                height: Math.max(center.theme.minActionTarget, implicitHeight)
                                runtime: center.runtime
                                theme: center.theme
                                motion: center.motion
                                compact: true
                                horizontalCompact: true
                                iconOnly: true
                                icon: DesktopIcons.actionGlyph("cancel")
                                title: "Cancel"
                                actionId: "NotificationContent.cancelClear"
                                onActivated: center.clearConfirmation.cancel()
                            }
                        }
                    }
                }
            }
            ShellText {
                width: parent.width
                visible: center.clearConfirmation.pending.length > 0
                runtime: center.runtime
                theme: center.theme
                text: "Clear saved notifications? Confirm with " + center.runtime.shellHint("NotificationContent.confirmClear") + " within 5 seconds or " + center.runtime.shellHint("NotificationContent.cancelClear") + " to cancel."
                color: center.theme.readableRoleColor("warning")
                wrapMode: Text.WordWrap
            }
            ShellText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                runtime: center.runtime
                theme: center.theme
                textRole: ShellText.Supporting
                text: "Couldn't save notification history"
                color: center.theme.readableRoleColor("critical")
                visible: center.notificationState.persistenceError.length > 0
                Accessible.role: Accessible.AlertMessage
                Accessible.name: text
            }
        }

        ShellSurface {
            id: emptyState
            anchors.fill: list
            implicitHeight: Math.max(center.theme.fontSize(148), emptyContents.implicitHeight + center.theme.spacing4 * 2)
            visible: center.groups.length === 0 && !center.appSettingsOpen
            theme: center.theme
            motion: center.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: center.theme.radiusLarge

            Column {
                id: emptyContents
                anchors.centerIn: parent
                spacing: center.theme.spacing3
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: center.notificationState.silent ? "󰂛" : "󰂜"
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: center.theme.fontSize(36)
                    color: center.theme.roleColor("notifications")
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: center.notificationState.silent ? "Notifications are paused" : "All caught up"
                    font.family: center.runtime.fontSans
                    font.pixelSize: center.theme.fontSize(17)
                    font.weight: Font.DemiBold
                    color: center.theme.textStrong
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: center.notificationState.historyEnabled ? "New saved notifications will appear here" : "History is off; popups may still appear. Use App settings to manage rules."
                    font.family: center.runtime.fontSans
                    font.pixelSize: center.theme.fontSize(10)
                    color: center.theme.textMuted
                }
            }
        }

        KeyHintStrip {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width
            runtime: center.runtime
            theme: center.theme
            hints: [
                {
                    shortcut: center.runtime.shellHint("NotificationContent.navigate"),
                    label: center.appSettingsOpen ? "Select app" : "Navigate"
                },
                {
                    shortcut: center.runtime.shellHint("NotificationContent.groups"),
                    label: "Groups"
                }
            ]
        }

        ListView {
            id: list
            anchors {
                top: header.bottom
                right: parent.right
                bottom: footer.top
                left: parent.left
                topMargin: center.theme.spacing4
                bottomMargin: center.theme.spacing2
            }
            visible: !center.appSettingsOpen
            model: center.rows
            cacheBuffer: 120
            spacing: center.theme.spacing3
            clip: true
            currentIndex: center.selectedRowIndex
            boundsBehavior: Flickable.StopAtBounds

            remove: Transition {
                NumberAnimation {
                    property: "opacity"
                    to: 0
                    duration: center.motion.effectsFast
                    easing.type: center.motion.exitType
                    easing.bezierCurve: center.motion.exitCurve
                }
            }
            displaced: Transition {
                NumberAnimation {
                    properties: "x,y"
                    duration: center.motion.spatialFast
                    easing.type: center.motion.spatialType
                    easing.bezierCurve: center.motion.spatialCurve
                }
            }

            delegate: Item {
                id: groupItem
                required property var modelData
                readonly property var group: modelData.group
                readonly property bool expanded: center.expandedGroupKey === group.key
                readonly property var card: modelData.memberIndex >= 0 && rowLoader.item ? rowLoader.item.card : null
                width: ListView.view.width
                implicitHeight: rowLoader.item ? rowLoader.item.height : center.theme.fontSize(80)
                readonly property real layoutDestinationHeight: rowLoader.item && rowLoader.item.layoutDestinationHeight !== undefined ? rowLoader.item.layoutDestinationHeight : implicitHeight
                height: implicitHeight

                Loader {
                    id: rowLoader
                    width: parent.width
                    sourceComponent: groupItem.modelData.memberIndex < 0 ? groupHeader : groupMember
                }

                Component {
                    id: groupHeader
                    Item {
                        width: parent.width
                        height: Math.max(34, groupLabel.implicitHeight + center.theme.spacing2)

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: center.theme.spacing2

                            Text {
                                id: groupLabel
                                text: groupItem.group.name
                                color: center.theme.readableRoleColor("notifications")
                                font.family: center.runtime.fontSans
                                font.pixelSize: center.theme.fontSize(10)
                                font.weight: Font.DemiBold
                            }
                            Text {
                                text: groupItem.group.notifications.length + " notifications · " + groupItem.group.notifications.filter(item => !center.notificationState.isRead(item)).length + " unread " + (groupItem.expanded ? "󰅃" : "󰅀")
                                color: center.theme.textMuted
                                font.family: center.runtime.fontSans
                                font.pixelSize: center.theme.fontSize(9)
                            }
                        }
                        StateLayer {
                            theme: center.theme
                            motion: center.motion
                            cornerRadius: center.theme.radiusSmall
                            Accessible.role: Accessible.Button
                            Accessible.name: (groupItem.group.name || "Notifications") + ", " + groupItem.group.notifications.length + " notifications"
                            Accessible.description: groupItem.expanded ? "Collapse notification group" : "Expand notification group"
                            onActivated: {
                                center.selectedIndex = groupItem.modelData.groupIndex;
                                center.selectedMemberIndex = 0;
                                center.toggleExpanded();
                            }
                        }
                    }
                }

                Component {
                    id: groupMember
                    Item {
                        id: member
                        readonly property var modelData: groupItem.modelData.notification
                        readonly property int index: groupItem.modelData.memberIndex
                        readonly property bool stacked: !groupItem.expanded && groupItem.group.notifications.length > 1
                        width: groupItem.width
                        height: notificationCard.implicitHeight + (stacked ? center.theme.spacing3 + center.theme.spacing1 : 0)
                        readonly property real layoutDestinationHeight: notificationCard.layoutDestinationHeight + (stacked ? center.theme.spacing3 + center.theme.spacing1 : 0)
                        property alias card: notificationCard

                        Repeater {
                            model: member.stacked ? 2 : 0
                            delegate: SquircleSurface {
                                required property int index
                                x: center.theme.spacing2 * (2 - index)
                                y: notificationCard.height - center.theme.spacing3 * 2 + center.theme.spacing2 * (2 - index)
                                width: member.width - x * 2
                                height: center.theme.spacing3 * 2
                                cornerRadius: center.theme.radiusSmall
                                exponent: center.theme.squircleExponent
                                fillColor: index === 0 ? center.theme.layer2 : center.theme.layer3
                                borderColor: center.theme.subtleBorder
                                borderWidth: center.theme.borderThin
                            }
                        }

                        NotificationCard {
                            id: notificationCard
                            width: member.width
                            height: implicitHeight
                            notification: member.modelData
                            replyDraft: center.replyDraftFor(member.modelData)
                            read: center.notificationState.isRead(member.modelData)
                            runtime: center.runtime
                            theme: center.theme
                            motion: center.motion
                            notificationState: center.notificationState
                            groupCount: !groupItem || !groupItem.modelData ? 1 : groupItem.expanded ? 1 : groupItem.group.notifications.length
                            selected: !!groupItem && center.selectedIndex === groupItem.modelData.groupIndex && center.selectedMemberIndex === member.index
                            expanded: !!groupItem && groupItem.expanded && selected
                            policyOpen: center.policyOpen && selected
                            onPolicyRequested: center.policyOpen = !center.policyOpen
                            onCustomSnoozeRequested: center.openCustomSnooze(member.modelData)
                            onActivated: {
                                const sameSelection = center.selectedIndex === groupItem.modelData.groupIndex && center.selectedMemberIndex === member.index;
                                center.selectedIndex = groupItem.modelData.groupIndex;
                                center.selectedMemberIndex = member.index;
                                if (sameSelection)
                                    center.toggleExpanded();
                                else
                                    center.expandedGroupKey = groupItem.group.key;
                                center.rememberSelection();
                                center.focusKeyboard();
                            }
                            onDefaultRequested: {
                                if (!center.notificationState.invokeDefault(member.modelData))
                                    center.toggleExpanded();
                            }
                            onActionRequested: action => center.notificationState.invokeAction(member.modelData, action)
                            onReplyRequested: message => {
                                center.storeReplyDraft(member.modelData, "");
                                center.replyOwner = null;
                                center.replyEditing = false;
                                center.notificationState.sendReply(member.modelData, message);
                                center.focusKeyboard();
                            }
                            onReplyTextEdited: message => center.storeReplyDraft(member.modelData, message)
                            onReplyFocusRequested: {
                                center.selectedIndex = groupItem.modelData.groupIndex;
                                center.selectedMemberIndex = member.index;
                                center.rememberSelection();
                                center.focusReply();
                            }
                            onReplyFocusChanged: focused => {
                                if (focused) {
                                    center.replyOwner = member.modelData;
                                    center.replyEditing = true;
                                }
                            }
                            onReplyFinished: {
                                center.replyOwner = null;
                                center.replyEditing = false;
                                center.focusKeyboard();
                            }
                            onReadToggled: center.notificationState.toggleRead(member.modelData)
                            onDismissRequested: center.dismissNotification(member.modelData)
                        }
                    }
                }
            }
            onCurrentIndexChanged: if (currentIndex >= 0)
                positionViewAtIndex(currentIndex, ListView.Contain)
        }

        NotificationAppSettings {
            id: appSettings
            anchors.fill: list
            visible: center.appSettingsOpen
            notificationState: center.notificationState
            runtime: center.runtime
            theme: center.theme
            motion: center.motion
            onKeyboardRequested: center.focusKeyboard()
        }

        FocusScope {
            id: keySink
            anchors.fill: parent
            focus: center.engaged

            Keys.onPressed: event => {
                if (event.isAutoRepeat && event.key === center.runtime.shellKeyCode("activity", "Escape")) {
                    event.accepted = true;
                    return;
                }
                if (center.clearConfirmation.pending) {
                    if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationContent.confirmClear", event.key, event.modifiers))
                        center.confirmClearAll();
                    else if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationContent.cancelClear", event.key, event.modifiers))
                        center.clearConfirmation.cancel();
                    event.accepted = true;
                    return;
                }
                if (center.appSettingsOpen && appSettings.resetMode) {
                    if (event.key === center.runtime.shellKeyCode("activity", "Tab") || event.key === center.runtime.shellKeyCode("activity", "Backtab")) {
                        event.accepted = false;
                        return;
                    }
                    if (event.key === center.runtime.shellKeyCode("activity", "Escape") || event.key === center.runtime.shellKeyCode("activity", "Backspace")) {
                        if (!event.isAutoRepeat)
                            center.navigateBack();
                    } else
                        appSettings.handleResetKey(event.key, event.modifiers, event.isAutoRepeat);
                    event.accepted = true;
                    return;
                }
                if (center.runtime.shellMatchesHint("NotificationContent.apps", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        applicationSettingsAction.trigger();
                    event.accepted = true;
                    return;
                }
                if (center.appSettingsOpen) {
                    if (!appSettings.editing && center.runtime.shellMatchesHint("ResetList.open", event.key, event.modifiers)) {
                        if (!event.isAutoRepeat && appSettings.selectedApp && appSettings.resetFields.some(field => field.enabled))
                            appSettings.resetMode = true;
                        event.accepted = true;
                        return;
                    }
                    if (event.key === center.runtime.shellKeyCode("activity", "Escape") || event.key === center.runtime.shellKeyCode("activity", "Backspace")) {
                        if (!event.isAutoRepeat)
                            center.navigateBack();
                    } else if (center.runtime.shellNavigates("activity", "down", event.key, "all", event.modifiers)) {
                        appSettings.move(1);
                    } else if (center.runtime.shellNavigates("activity", "up", event.key, "all", event.modifiers)) {
                        appSettings.move(-1);
                    } else if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationCard.defaults", event.key, event.modifiers)) {
                        appSettings.reset();
                    } else if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationCard.snoozeShort", event.key, event.modifiers)) {
                        appSettings.snooze(15);
                    } else if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationCard.snoozeHour", event.key, event.modifiers)) {
                        appSettings.snooze(60);
                    } else if (!event.isAutoRepeat && center.runtime.shellMatchesHint("NotificationCard.snoozeCustom", event.key, event.modifiers)) {
                        appSettings.editSnooze();
                    } else if (!event.isAutoRepeat) {
                        const field = Policy.applicationFields().find(entry => center.runtime.shellMatchesHint(entry.action, event.key, event.modifiers));
                        if (field)
                            appSettings.toggle(field.key);
                    }
                    event.accepted = true;
                    return;
                }
                const appActions = {
                    "NotificationCard.popup": "popups",
                    "NotificationCard.history": "history",
                    "NotificationCard.silent": "silent",
                    "NotificationCard.criticalOnly": "criticalOnly",
                    "NotificationCard.privatePreview": "privatePreview",
                    "NotificationCard.defaults": "defaults",
                    "NotificationCard.snoozeShort": "snoozeShort",
                    "NotificationCard.snoozeHour": "snoozeHour",
                    "NotificationCard.snoozeCustom": "snoozeCustom"
                };
                const appAction = Object.keys(appActions).find(action => center.runtime.shellMatchesHint(action, event.key, event.modifiers));
                if (center.runtime.shellMatchesHint("NotificationCard.policy", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat && center.selectedGroup()) {
                        if (center.expandedGroupKey !== center.selectedGroup().key)
                            center.expandedGroupKey = center.selectedGroup().key;
                        center.policyOpen = !center.policyOpen;
                        Qt.callLater(center.ensureSelectedVisible);
                    }
                    event.accepted = true;
                } else if (appAction) {
                    const notification = center.selectedNotification();
                    if (notification && center.expandedGroupKey === center.selectedGroup().key && center.policyOpen) {
                        if (!event.isAutoRepeat) {
                            const name = appActions[appAction];
                            const prefs = center.notificationState.applicationPreferences(notification);
                            if (name === "defaults")
                                center.notificationState.resetApplicationPreferences(notification);
                            else if (name === "snoozeShort")
                                center.notificationState.snoozeApplication(notification, center.notificationState.applicationSnoozeRemaining(notification) > 0 ? 0 : 15);
                            else if (name === "snoozeHour") {
                                if (center.notificationState.applicationSnoozeRemaining(notification) === 0)
                                    center.notificationState.snoozeApplication(notification, 60);
                            } else if (name === "snoozeCustom")
                                center.openCustomSnooze(notification);
                            else
                                center.notificationState.setApplicationPreference(notification, name, ["popups", "history"].includes(name) ? prefs[name] === false : prefs[name] !== true);
                        }
                        event.accepted = true;
                    }
                } else if (center.runtime.shellChoiceIndex(event.key, event.modifiers, 9) >= 0) {
                    const group = center.selectedGroup();
                    const index = center.runtime.shellChoiceIndex(event.key, event.modifiers, 9);
                    const actions = center.notificationState.explicitActions(center.selectedNotification());
                    if (!event.isAutoRepeat && group && index < (center.expandedGroupKey === group.key ? actions.length : Math.min(2, actions.length)))
                        center.notificationState.invokeAction(center.selectedNotification(), index);
                    event.accepted = true;
                } else if (event.key === center.runtime.shellKeyCode("activity", "Escape")) {
                    center.navigateBack();
                    event.accepted = true;
                } else if (center.runtime.shellNavigates("activity", "up", event.key, "all", event.modifiers)) {
                    center.navigate(-1);
                    event.accepted = true;
                } else if (center.runtime.shellNavigates("activity", "down", event.key, "all", event.modifiers)) {
                    center.navigate(1);
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.history", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        historyAction.trigger();
                    event.accepted = true;
                } else if (center.runtime.shellNavigates("activity", "left", event.key, "all", event.modifiers) || center.runtime.shellNavigates("activity", "right", event.key, "all", event.modifiers)) {
                    center.selectGroup((center.runtime.shellNavigates("activity", "left", event.key, "all", event.modifiers)) ? -1 : 1);
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.presentation", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        presentationAction.trigger();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.markAllRead", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        markAllReadAction.trigger();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.markAllUnread", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        markAllUnreadAction.trigger();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationCard.mark", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        center.notificationState.toggleRead(center.selectedNotification());
                    event.accepted = true;
                } else if (event.key === center.runtime.shellKeyCode("activity", "U") || event.key === center.runtime.shellKeyCode("activity", "PageUp") || event.key === center.runtime.shellKeyCode("activity", "D") || event.key === center.runtime.shellKeyCode("activity", "PageDown")) {
                    const rowHeight = list.currentItem ? list.currentItem.height + list.spacing : 92;
                    const steps = Math.max(1, Math.floor(list.height / Math.max(1, rowHeight) / 2));
                    center.selectGroup(((event.key === center.runtime.shellKeyCode("activity", "D") || event.key === center.runtime.shellKeyCode("activity", "PageDown")) ? 1 : -1) * steps);
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.expand", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        center.toggleExpanded();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationCard.reply", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        center.focusReply();
                    event.accepted = true;
                } else if (event.key === center.runtime.shellKeyCode("activity", "Return") || event.key === center.runtime.shellKeyCode("activity", "Enter")) {
                    if (!event.isAutoRepeat && !center.notificationState.invokeDefault(center.selectedNotification()))
                        center.toggleExpanded();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationCard.dismiss", event.key, event.modifiers) || event.key === center.runtime.shellKeyCode("activity", "Backspace")) {
                    if (!event.isAutoRepeat)
                        center.dismissSelected();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.silent", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        silentAction.trigger();
                    event.accepted = true;
                } else if (center.runtime.shellMatchesHint("NotificationContent.clearAll", event.key, event.modifiers)) {
                    if (!event.isAutoRepeat)
                        clearAllAction.trigger();
                    event.accepted = true;
                }
            }
        }
    }
}
