import QtQuick
import Quickshell
import Quickshell.Services.Notifications
import Quickshell.Io
import "NotificationJournal.js" as Journal
import "NotificationPolicy.js" as Policy
import "ToastQueue.js" as ToastQueue
import "NotificationSemantics.js" as NotificationSemantics
import "DailySchedule.js" as Schedule

QtObject {
    id: root
    required property RuntimeConfig runtime

    // NotificationState is the sole owner of the freedesktop server, durable
    // Activity records, visual presentation policy, and live action handles.
    property ListModel popups: ListModel {}
    property int popupRevision: 0
    readonly property int maxToasts: 3
    readonly property bool popupVisible: popups.count > 0 && !locked
    property var sceneDelivery: null
    readonly property bool manualSilent: sceneDelivery === null ? settings.value("silent") : sceneDelivery.silent
    readonly property bool manualSilentOverridden: sceneDelivery === null && settings.has("silent")
    function resetManualSilent(): void {
        if (sceneDelivery === null)
            settings.reset("silent");
    }
    readonly property var quietDefaults: runtime.notificationQuietHours
    readonly property var quietOverrides: settings.has("quiet") ? settings.overrides.quiet : ({})
    readonly property bool quietEnabled: quietValue("enabled")
    readonly property int quietStart: quietValue("startMinute")
    readonly property int quietEnd: quietValue("endMinute")
    readonly property int quietDays: quietValue("days")
    property double clockMs: Date.now()
    property double temporarySilentUntil: 0
    property double quietPauseUntil: 0
    // Runtime-only deadlines remain valid across a shell restart but never
    // become durable preference overrides or survive the login session.
    property var snoozedApplications: ({})
    property FileView snoozeSession: FileView {
        id: snoozeFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell-app-snoozes.json"
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onLoaded: root.restoreSnoozes()
    }
    function activeSnoozes(values): var {
        const now = Date.now();
        const active = {};
        if (!values || typeof values !== "object" || Array.isArray(values))
            return active;
        let count = 0;
        for (const [key, deadline] of Object.entries(values)) {
            if (count >= 128)
                break;
            if (key.length > 0 && key.length <= 256 && Number.isSafeInteger(deadline) && deadline > now && deadline <= now + 86400000) {
                active[key] = deadline;
                count += 1;
            }
        }
        return active;
    }
    function restoreSnoozes(): void {
        try {
            snoozedApplications = activeSnoozes(JSON.parse(snoozeFile.text()));
        } catch (_) {
            snoozedApplications = {};
        }
    }
    function persistSnoozes(): void {
        snoozeFile.setText(JSON.stringify(snoozedApplications));
    }
    property Timer snoozeClock: Timer {
        interval: 15000
        repeat: true
        running: Object.keys(root.snoozedApplications).length > 0
        onTriggered: {
            root.clockMs = Date.now();
            const active = {};
            for (const [key, deadline] of Object.entries(root.snoozedApplications))
                if (deadline > root.clockMs)
                    active[key] = deadline;
            if (Object.keys(active).length !== Object.keys(root.snoozedApplications).length) {
                root.snoozedApplications = active;
                root.persistSnoozes();
            }
        }
    }
    function applicationSnoozeRemaining(notification): int {
        const now = clockMs;
        return Policy.snoozeMinutes(snoozedApplications[applicationKey(notification)] || 0, now);
    }
    function snoozeApplication(notification, minutes: int): void {
        if (!Number.isSafeInteger(minutes) || minutes < 0 || minutes > 1440)
            return;
        const key = applicationKey(notification);
        if (!key || key.endsWith(":"))
            return;
        clockMs = Date.now();
        const next = Object.assign({}, snoozedApplications);
        if (minutes > 0)
            next[key] = clockMs + minutes * 60000;
        else
            delete next[key];
        snoozedApplications = next;
        persistSnoozes();
        if (minutes > 0)
            hideApplicationPopups(key, true);
    }
    readonly property bool quietActive: quietEnabled && Schedule.activeAt(new Date(clockMs), quietStart, quietEnd, quietDays)
    readonly property bool temporarilySilent: temporarySilentUntil > clockMs
    readonly property bool silent: manualSilent || temporarilySilent || (quietActive && quietPauseUntil <= clockMs)
    readonly property string suppressionLabel: presentation ? "Presentation mode" : temporarilySilent ? Math.max(1, Math.ceil((temporarySilentUntil - clockMs) / 60000)) + " min remaining" : manualSilent ? "Silenced until enabled" : quietActive && quietPauseUntil <= clockMs ? "Scheduled quiet hours" : "Ordinary alerts enabled"
    property Timer quietClock: Timer {
        interval: 15000
        repeat: true
        running: root.quietEnabled || root.temporarySilentUntil > 0 || root.quietPauseUntil > 0
        triggeredOnStart: true
        onTriggered: {
            root.clockMs = Date.now();
            if (root.temporarySilentUntil <= root.clockMs)
                root.temporarySilentUntil = 0;
            if (root.quietPauseUntil <= root.clockMs)
                root.quietPauseUntil = 0;
        }
    }
    readonly property bool presentation: sceneDelivery === null ? settings.value("presentation") : sceneDelivery.presentation
    readonly property bool historyEnabled: settings.value("historyEnabled")
    property bool outputFullscreen: false
    property string preferredOutput: ""
    property var outputCapacities: ({})
    property var frameDocksByOutput: ({})
    readonly property bool locked: ["requested", "locked"].includes(lockState.text().trim())
    property var journal: []
    // Live notifications are already owned by this bounded record index.
    // Do not maintain a second QObject-keyed lookup beside the journal.
    property var liveById: ({})
    property int nextRecord: 0
    readonly property var history: journal.map(record => liveById[record.recordId] || record)
    readonly property int count: history.length
    readonly property int unreadCount: journal.filter(record => !record.read).length
    readonly property bool hasCriticalUnread: journal.some(record => record.urgency === NotificationUrgency.Critical && !record.read)
    property string persistenceError: ""
    property string focusRecordId: ""
    property int focusRequestSerial: 0

    // The native ext-session-lock process publishes only a small, atomic
    // session-state marker. No polling, second notification service, or
    // lock-screen notifications are needed.
    property FileView sessionLock: FileView {
        id: lockState
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell-session-lock.state"
        watchChanges: true
        blockLoading: true
        printErrors: false
        onFileChanged: reload()
    }

    property PreferenceStore preferences: PreferenceStore {
        id: settings
        category: "Notifications"
        defaults: ({
                silent: root.runtime.notificationSilent,
                presentation: root.runtime.notificationPresentation,
                historyEnabled: root.runtime.notificationHistoryEnabled,
                quiet: root.runtime.notificationQuietHours,
                applications: {}
            })
        objectConstraints: ({
                quiet: root.runtime.constraints.notificationQuietHours
            })
        validators: ({
                applications: Policy.validApplicationOverrides
            })
    }

    property FileView historyFile: FileView {
        id: archiveFile
        path: Quickshell.stateDir + "/notifications.json"
        blockLoading: true
        atomicWrites: true
        printErrors: false
        onSaveFailed: error => root.persistenceError = String(error)
        onSaved: root.persistenceError = ""
    }
    property Timer saveTimer: Timer {
        interval: 300
        repeat: false
        onTriggered: archiveFile.setText(Journal.serialize(root.journal))
    }

    onSilentChanged: {
        if (silent)
            concealOrdinaryPopups();
    }
    onLockedChanged: {
        if (locked)
            hidePopup();
    }
    onOutputFullscreenChanged: {
        if (outputFullscreen)
            concealOrdinaryPopups();
    }
    onPresentationChanged: {
        if (presentation)
            hidePopup();
    }
    function toggleSilent(): void {
        if (sceneDelivery !== null) {
            sceneDelivery = Object.assign({}, sceneDelivery, {
                silent: !manualSilent
            });
            return;
        }
        clockMs = Date.now();
        const wasSilent = silent;
        const wasManual = manualSilent;
        temporarySilentUntil = 0;
        if (wasSilent && quietActive)
            quietPauseUntil = Schedule.nextTransition(new Date(clockMs), quietStart, quietEnd, quietDays);
        else
            quietPauseUntil = 0;
        if (wasSilent && !wasManual)
            return;
        settings.set("silent", !wasSilent);
    }

    function silenceFor(minutes: int): void {
        if (!Number.isSafeInteger(minutes) || minutes <= 0 || minutes * 60000 > 8640000000000000 - Date.now())
            return;
        clockMs = Date.now();
        temporarySilentUntil = clockMs + minutes * 60000;
    }

    function validQuietPreference(key: string, value: var): bool {
        if (key === "enabled")
            return typeof value === "boolean";
        if (!["startMinute", "endMinute", "days"].includes(key))
            return false;
        const rule = runtime.constraints.notificationQuietHours[key];
        return Number.isInteger(value) && value >= rule.min && value <= rule.max;
    }

    function quietValue(key: string): var {
        const value = quietOverrides[key];
        return validQuietPreference(key, value) ? value : quietDefaults[key];
    }

    function setQuietPreference(key: string, value: var): void {
        if (!validQuietPreference(key, value))
            return;
        clockMs = Date.now();
        quietPauseUntil = 0;
        settings.set("quiet", Object.assign({}, quietOverrides, {
            [key]: value
        }));
    }

    function resetQuietField(key: string): void {
        const next = Object.assign({}, quietOverrides);
        delete next[key];
        if (Object.keys(next).length > 0)
            settings.set("quiet", next);
        else
            settings.reset("quiet");
        quietPauseUntil = 0;
        clockMs = Date.now();
    }

    function resetQuietHours(): void {
        settings.reset("quiet");
        quietPauseUntil = 0;
        clockMs = Date.now();
    }

    function togglePresentation(): void {
        if (sceneDelivery !== null)
            sceneDelivery = Object.assign({}, sceneDelivery, {
                presentation: !presentation
            });
        else
            settings.set("presentation", !presentation);
    }

    function toggleHistory(): void {
        settings.set("historyEnabled", !historyEnabled);
    }

    function resetPresentation(): void {
        if (sceneDelivery === null)
            settings.reset("presentation");
    }

    function resetHistory(): void {
        settings.reset("historyEnabled");
    }

    readonly property var managedApplications: {
        const overrides = settings.value("applications");
        const declared = runtime.notificationApplications;
        const observed = {};
        for (const record of history) {
            const key = applicationKey(record);
            if (key && !key.endsWith(":"))
                observed[key] = record.appName || key.replace(/^(desktop|name):/, "");
        }
        return [...new Set([...Object.keys(declared), ...Object.keys(overrides), ...Object.keys(snoozedApplications), ...Object.keys(observed)])].sort().map(key => ({
                    key: key,
                    name: overrides[key]?.name || declared[key]?.name || observed[key] || key.replace(/^(desktop|name):/, "")
                }));
    }

    function applicationKey(notification): string {
        return typeof notification === "string" ? notification : NotificationSemantics.groupKey(notification);
    }

    function applicationPreferences(notification): var {
        const key = applicationKey(notification);
        const all = settings.value("applications");
        return Object.assign({}, runtime.notificationApplications[key] || {}, all[key] || {});
    }

    function applicationFieldOverridden(notification, field: string): bool {
        const key = applicationKey(notification);
        const all = settings.has("applications") ? settings.overrides.applications : {};
        return Object.prototype.hasOwnProperty.call(all[key] || {}, field);
    }

    function applicationCanReset(notification): bool {
        const key = applicationKey(notification);
        const all = settings.has("applications") ? settings.overrides.applications : {};
        return Object.keys(all[key] || {}).some(field => field !== "name") || applicationSnoozeRemaining(key) > 0;
    }

    function resetApplicationField(notification, field: string): void {
        if (!Policy.applicationFields().some(entry => entry.key === field) || !applicationFieldOverridden(notification, field))
            return;
        const all = Object.assign({}, settings.overrides.applications);
        const key = applicationKey(notification);
        const next = Object.assign({}, all[key]);
        delete next[field];
        if (Object.keys(next).some(name => name !== "name"))
            all[key] = next;
        else
            delete all[key];
        if (Object.keys(all).length > 0)
            settings.set("applications", all);
        else
            settings.reset("applications");
        if (field === "popups" || field === "silent")
            hideApplicationPopups(key);
    }

    function resetApplicationPreferences(notification): void {
        const all = Object.assign({}, settings.has("applications") ? settings.overrides.applications : {});
        const key = applicationKey(notification);
        delete all[key];
        if (Object.keys(all).length > 0)
            settings.set("applications", all);
        else
            settings.reset("applications");
        hideApplicationPopups(key);
        snoozeApplication(key, 0);
    }

    function setApplicationPreference(notification, field: string, value: bool): void {
        if (!Policy.applicationFields().some(entry => entry.key === field))
            return;
        const all = Object.assign({}, settings.has("applications") ? settings.overrides.applications : {});
        const key = applicationKey(notification);
        const updated = Object.assign({}, all[key] || {});
        updated[field] = value;
        if (typeof notification !== "string" && notification.appName)
            updated.name = notification.appName;
        all[key] = updated;
        settings.set("applications", all);
        if ((field === "popups" || field === "silent") && (field === "popups" ? !value : value))
            hideApplicationPopups(key);
        if ((field === "criticalOnly" || field === "privatePreview") && value)
            hideApplicationPopups(key);
    }

    Component.onCompleted: {
        journal = Journal.restore(archiveFile.text());
        nextRecord = journal.length;
        if (snoozeFile.loaded)
            restoreSnoozes();
    }

    // A normal systemd/Quickshell restart should not lose the final 300 ms
    // of coalesced updates. One blocking atomic write on teardown is bounded
    // by Journal.maxBytes and happens after the UI stops accepting input.
    Component.onDestruction: {
        snoozeFile.blockWrites = true;
        persistSnoozes();
        if (saveTimer.running) {
            saveTimer.stop();
            archiveFile.blockWrites = true;
            archiveFile.setText(Journal.serialize(journal));
        }
    }

    function resetDeliveryPreferences(): void {
        temporarySilentUntil = 0;
        quietPauseUntil = 0;
        clockMs = Date.now();
        if (sceneDelivery !== null) {
            sceneDelivery = {
                silent: runtime.notificationSilent,
                presentation: runtime.notificationPresentation
            };
            settings.resetMany(["historyEnabled", "quiet"]);
        } else
            settings.resetMany(["silent", "presentation", "historyEnabled", "quiet"]);
    }

    function resetToDeclared(): void {
        resetDeliveryPreferences();
        settings.reset("applications");
    }

    function scheduleSave(): void {
        saveTimer.restart();
    }

    function recordKey(notification): string {
        if (!notification)
            return "";
        if (notification.recordId)
            return notification.recordId;
        return Object.keys(liveById).find(key => liveById[key] === notification) || "";
    }

    // A retained Notification keeps its QML wrapper after the notification
    // server destroys its protocol handle. Only tracked server members may
    // receive an action or a second close request.
    function isLive(notification): bool {
        return !!notification && !notification.historical && server.trackedNotifications.values.includes(notification);
    }

    function isRead(notification): bool {
        const key = recordKey(notification);
        return !!key && journal.some(record => record.recordId === key && record.read);
    }

    function setRead(notification, read: bool): void {
        const key = recordKey(notification);
        if (!key || !journal.some(record => record.recordId === key))
            return;
        journal = journal.map(record => record.recordId === key ? Object.assign({}, record, {
                read
            }) : record);
        scheduleSave();
    }

    function toggleRead(notification): void {
        setRead(notification, !isRead(notification));
    }

    function markAllRead(): void {
        journal = journal.map(record => (Object.assign({}, record, {
                    read: true
                })));
        scheduleSave();
    }

    function markAllUnread(): void {
        journal = journal.map(record => (Object.assign({}, record, {
                    read: false
                })));
        scheduleSave();
    }

    function updateRecord(notification): void {
        const key = recordKey(notification);
        if (!key)
            return;
        const previous = journal.find(record => record.recordId === key);
        if (!previous)
            return;
        journal = journal.map(record => record.recordId === key ? Journal.snapshot(notification, key, previous.when, record.read) : record);
        scheduleSave();
    }

    function closeRecord(notification, reason): void {
        const key = recordKey(notification);
        if (!key)
            return;
        // A replaced sender may close its old QObject after the new handle
        // has reused this record. Never invalidate the replacement's actions.
        if (liveById[key] === notification) {
            const next = Object.assign({}, liveById);
            delete next[key];
            liveById = next;
        }
        // Retain only inert record metadata. Close reasons are not callbacks.
        journal = journal.map(record => record.recordId === key ? Object.assign({}, record, {
                closeReason: Number(reason) || 0
            }) : record);
        scheduleSave();
    }

    function applyJournal(records): void {
        const previous = journal;
        const next = Journal.compact(records);
        const keep = new Set(next.map(item => item.recordId));
        // Releasing pruned live handles is essential when a sender produces
        // thousands of persistent notifications with no expiry.
        const nextLive = Object.assign({}, liveById);
        for (const record of previous) {
            if (keep.has(record.recordId))
                continue;
            const live = nextLive[record.recordId];
            delete nextLive[record.recordId];
            if (isLive(live) && live.tracked)
                live.tracked = false;
        }
        liveById = nextLive;
        journal = next;
        scheduleSave();
    }

    function acceptNotification(notification): void {
        const policy = applicationPreferences(notification);
        const isTransient = !!notification.transient;
        // Retain transient notifications only for the life of their visible
        // popup; they never become durable Activity records.
        notification.tracked = true;
        const prior = !isTransient && journal.slice().reverse().find(record => record.protocolId === notification.id && record.appName === notification.appName && (notification.lastGeneration || liveById[record.recordId] === notification));
        const key = prior ? prior.recordId : String(Date.now()) + "-" + (++nextRecord);
        if (!isTransient && historyEnabled && policy.history !== false) {
            const record = Journal.snapshot(notification, key, prior ? prior.when : Date.now(), prior ? prior.read : false);
            applyJournal([...journal.filter(item => item.recordId !== key), record]);
            const nextLive = Object.assign({}, liveById);
            nextLive[key] = notification;
            liveById = nextLive;
        }
        const update = () => updateRecord(notification);
        for (const name of ["summaryChanged", "bodyChanged", "appIconChanged", "urgencyChanged"])
            if (notification[name])
                notification[name].connect(update);
        notification.closed.connect(reason => closeRecord(notification, reason));

        const critical = notification.urgency === NotificationUrgency.Critical;
        const snoozed = Policy.snoozeBlocks(snoozedApplications[applicationKey(notification)] || 0, Date.now(), critical);
        const show = !notification.lastGeneration && policy.popups !== false && policy.silent !== true && !snoozed && (!policy.criticalOnly || critical) && Policy.mayShowToast(locked, presentation, outputFullscreen, silent, critical);
        if (show)
            showPopup(notification);
        else if (isTransient || !historyEnabled || policy.history === false)
            notification.expire();
    }

    property NotificationServer server: NotificationServer {
        keepOnReload: true
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: false
        actionsSupported: true
        actionIconsSupported: true
        imageSupported: true
        inlineReplySupported: true
        onNotification: notification => root.acceptNotification(notification)
    }

    function explicitActions(notification): var {
        return notification && !notification.historical ? NotificationSemantics.explicitActions(notification.actions) : [];
    }

    function safeActionIcon(notification, action): string {
        return Policy.safeActionIcon(action ? action.identifier : "", !!(notification && !notification.historical && notification.hasActionIcons));
    }

    function bodyMarkup(notification): string {
        return Policy.safeBody(notification ? notification.body : "");
    }

    function openBodyLink(link: string): void {
        if (locked)
            return;
        const safe = Policy.permittedUrl(link);
        if (safe && runtime.urlOpen)
            Quickshell.execDetached([runtime.urlOpen, safe]);
    }

    function defaultAction(notification): var {
        return notification && !notification.historical ? NotificationSemantics.defaultAction(notification.actions) : null;
    }

    function hasDefaultAction(notification): bool {
        return !!defaultAction(notification);
    }

    function timeoutFor(notification): real {
        return NotificationSemantics.timeoutMs(notification.expireTimeout, notification.urgency, NotificationUrgency.Critical, NotificationUrgency.Low);
    }

    function visibleCountForOutput(outputName: string): int {
        // popupRevision invalidates this model query for each output surface.
        const revision = popupRevision;
        let count = 0;
        for (let i = 0; i < popups.count; ++i) {
            const item = popups.get(i);
            if (item.outputName === outputName && !item.evicted)
                count++;
        }
        return count;
    }

    function setOutputCapacity(outputName: string, slots: int): void {
        if (!outputName || outputCapacities[outputName] === slots)
            return;
        const next = Object.assign({}, outputCapacities);
        next[outputName] = slots;
        outputCapacities = next;
        rebalancePopups(Date.now());
        popupRevision++;
    }

    function setFrameDocks(outputName: string, docks: var): void {
        if (!outputName)
            return;
        const next = Object.assign({}, frameDocksByOutput);
        next[outputName] = docks;
        frameDocksByOutput = next;
    }

    function moveOrphanedPopups(validOutputs: var): void {
        const names = new Set(validOutputs || []);
        const fallback = names.has(preferredOutput) ? preferredOutput : Array.from(names)[0] || "";
        if (!fallback)
            return;
        let changed = false;
        for (let i = 0; i < popups.count; ++i) {
            if (!names.has(popups.get(i).outputName)) {
                popups.setProperty(i, "outputName", fallback);
                changed = true;
            }
        }
        if (changed) {
            rebalancePopups(Date.now());
            popupRevision++;
            schedulePopups();
        }
    }

    function rebalancePopups(now: real): void {
        const entries = [];
        for (let i = 0; i < popups.count; ++i)
            entries.push(popups.get(i));
        const layout = ToastQueue.layoutByOutput(entries, outputCapacities, maxToasts, now, 220);
        for (let i = 0; i < layout.length; ++i) {
            const current = entries[i];
            const next = layout[i];
            // Set the exit direction before changing phase, so the delegate
            // never briefly starts a horizontal shrink during eviction.
            if (current.evicted !== next.evicted)
                popups.setProperty(i, "evicted", next.evicted);
            if (current.phase !== next.phase)
                popups.setProperty(i, "phase", next.phase);
            if (current.slot !== next.slot)
                popups.setProperty(i, "slot", next.slot);
            if (current.removeAt !== next.removeAt)
                popups.setProperty(i, "removeAt", next.removeAt);
        }
        // Keep a bounded exit layer during exceptional notification floods.
        // Normally all three old cards remain until their exit completes.
        for (let i = popups.count - 1; i >= 0 && popups.count > maxToasts * 2 * Math.max(1, Quickshell.screens.length); --i) {
            if (popups.get(i).phase === "closing")
                popups.remove(i);
        }
    }

    function showPopup(notification): void {
        const now = Date.now();
        for (let i = popups.count - 1; i >= 0; --i) {
            if (popups.get(i).notification === notification)
                popups.remove(i);
        }
        const timeout = timeoutFor(notification);
        popups.insert(0, {
            notification: notification,
            outputName: preferredOutput || (Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""),
            phase: "visible",
            slot: 0,
            evicted: false,
            expires: timeout === 0 ? 0 : now + timeout,
            paused: false,
            remaining: 0,
            removeAt: 0
        });
        rebalancePopups(now);
        popupRevision++;
        schedulePopups();
    }

    function schedulePopups(): void {
        popupTimer.stop();
        if (!popups.count)
            return;
        let due = Infinity;
        for (let i = 0; i < popups.count; ++i) {
            const item = popups.get(i);
            if (item.phase === "closing")
                due = Math.min(due, item.removeAt);
            else if (!item.paused && item.expires > 0)
                due = Math.min(due, item.expires);
        }
        if (!Number.isFinite(due))
            return;
        popupTimer.interval = Math.max(1, due - Date.now());
        popupTimer.restart();
    }

    property Timer popupTimer: Timer {
        repeat: false
        onTriggered: {
            const now = Date.now();
            for (let i = root.popups.count - 1; i >= 0; --i) {
                const item = root.popups.get(i);
                if (item.phase === "closing" && item.removeAt <= now) {
                    // A ListModel.get() wrapper becomes invalid once its row
                    // is removed; capture every value before removal.
                    const notification = item.notification;
                    const key = root.recordKey(notification);
                    const recorded = !!key && root.journal.some(record => record.recordId === key);
                    const expire = !NotificationSemantics.retainActionsForActivity(notification, recorded);
                    root.popups.remove(i);
                    if (expire && root.isLive(notification))
                        notification.expire();
                } else if (item.phase === "visible" && !item.paused && item.expires > 0 && item.expires <= now) {
                    root.popups.setProperty(i, "phase", "closing");
                    root.popups.setProperty(i, "removeAt", now + 220);
                }
            }
            root.rebalancePopups(now);
            root.popupRevision++;
            root.schedulePopups();
        }
    }

    function pausePopup(notification, pause: bool): void {
        for (let i = 0; i < popups.count; ++i) {
            const item = popups.get(i);
            if (item.notification !== notification || item.phase !== "visible" || item.paused === pause)
                continue;
            if (pause) {
                popups.setProperty(i, "remaining", item.expires > 0 ? Math.max(1, item.expires - Date.now()) : 0);
                popups.setProperty(i, "paused", true);
            } else {
                popups.setProperty(i, "expires", item.remaining > 0 ? Date.now() + item.remaining : 0);
                popups.setProperty(i, "paused", false);
            }
        }
        schedulePopups();
    }

    function hideApplicationPopups(groupKey: string, ordinaryOnly = false): void {
        for (let i = popups.count - 1; i >= 0; --i) {
            const item = popups.get(i);
            const notification = item.notification;
            if (notification && NotificationSemantics.groupKey(notification) === groupKey && (!ordinaryOnly || notification.urgency !== NotificationUrgency.Critical)) {
                popups.remove(i);
                if ((notification.transient || !recordKey(notification)) && isLive(notification))
                    notification.expire();
            }
        }
        rebalancePopups(Date.now());
        popupRevision++;
        schedulePopups();
    }

    function concealOrdinaryPopupsOnOutput(outputName: string): void {
        for (let i = popups.count - 1; i >= 0; --i) {
            const item = popups.get(i);
            const notification = item.notification;
            if (item.outputName === outputName && notification && notification.urgency !== NotificationUrgency.Critical) {
                popups.remove(i);
                if (notification.transient && isLive(notification))
                    notification.expire();
            }
        }
        rebalancePopups(Date.now());
        popupRevision++;
        schedulePopups();
    }

    function concealOrdinaryPopups(): void {
        for (let i = popups.count - 1; i >= 0; --i) {
            const item = popups.get(i);
            const notification = item.notification;
            if (notification && notification.urgency !== NotificationUrgency.Critical) {
                popups.remove(i);
                if (notification.transient && isLive(notification))
                    notification.expire();
            }
        }
        rebalancePopups(Date.now());
        popupRevision++;
        schedulePopups();
    }

    function hidePopup(notification): void {
        if (!notification) {
            for (let i = 0; i < popups.count; ++i) {
                const item = popups.get(i);
                if (isLive(item.notification) && (item.notification.transient || !recordKey(item.notification)))
                    item.notification.expire();
            }
            popups.clear();
        } else {
            const now = Date.now();
            for (let i = 0; i < popups.count; ++i) {
                if (popups.get(i).notification === notification) {
                    popups.setProperty(i, "phase", "closing");
                    popups.setProperty(i, "removeAt", now + 220);
                    break;
                }
            }
        }
        rebalancePopups(Date.now());
        popupRevision++;
        schedulePopups();
    }

    function dismiss(notification): void {
        if (!notification)
            return;
        hidePopup(notification);
        const key = recordKey(notification);
        const stored = !!key && journal.some(record => record.recordId === key);
        if (stored)
            // applyJournal releases its live handle via tracked = false.
            applyJournal(journal.filter(record => record.recordId !== key));
        else if (isLive(notification))
            // Nonpersistent (including transient) records have no journal owner.
            notification.dismiss();
    }

    function invokeDefault(notification): bool {
        if (!isLive(notification) || locked)
            return false;
        const action = NotificationSemantics.defaultAction(notification.actions);
        if (!action)
            return false;
        setRead(notification, true);
        hidePopup(notification);
        action.invoke();
        return true;
    }

    function invokeAction(notification, index: int): void {
        const actions = explicitActions(notification);
        if (!isLive(notification) || locked || index < 0 || index >= actions.length)
            return;
        setRead(notification, true);
        hidePopup(notification);
        actions[index].invoke();
    }

    function sendReply(notification, message: string): void {
        if (!isLive(notification) || locked || !notification.hasInlineReply || !message.trim())
            return;
        setRead(notification, true);
        hidePopup(notification);
        notification.sendInlineReply(message);
    }

    function latestPopup(): var {
        for (let i = 0; i < popups.count; ++i) {
            const item = popups.get(i);
            if (item.phase === "visible" && !item.evicted && isLive(item.notification))
                return item.notification;
        }
        return null;
    }

    function requestFocusLatest(): void {
        const selected = latestPopup() || (history.length > 0 ? history[history.length - 1] : null);
        focusRecordId = recordKey(selected);
        focusRequestSerial++;
    }

    function dismissLatestPopup(): void {
        if (locked)
            return;
        const selected = latestPopup();
        if (selected)
            hidePopup(selected);
    }

    function invokeLatest(): bool {
        if (locked)
            return false;
        const selected = latestPopup() || (history.length > 0 ? history[history.length - 1] : null);
        return selected ? invokeDefault(selected) : false;
    }

    function clearAll(): void {
        hidePopup();
        // applyJournal closes live handles by releasing their tracked state;
        // dismissing them again after that release targets destroyed objects.
        applyJournal([]);
    }
}
