pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../../qml"

PaletteView {
    id: vault

    title: "Bitwarden Vault"
    placeholder: "Search vault items…"
    primaryLabel: selectedEntry && (selectedEntry.id === "__retry__" || selectedEntry.id === "__refresh__") ? "RETRY" : !ready ? vaultState === "unauthenticated" ? "SIGN IN" : "UNLOCK" : "VIEW"
    minimumHeight: 320
    maximumHeight: detailMode === "generator" ? 1050 : 710
    detailsMinimumHeight: detailMode === "generator" ? generatorOptions.kind === "passphrase" ? 740 : 870 : 620
    emptyMessage: vaultState === "unavailable" ? "BITWARDEN CLI UNAVAILABLE" : currentSearch > 0 || refreshing ? "SEARCHING VAULT" : vaultState === "unlocked" ? "NO MATCHES" : "VAULT LOCKED"
    feedback: detailMode === "generator" ? generatorMessage || "GENERATOR READY" : ready && saveFailed && (!statusMessage || statusMessage === "VAULT READY") ? "UNLOCK NOT SAVED · CHECK SECRET SERVICE" : statusMessage
    hideSearchInDetails: detailMode === "generator"
    detailSelectionLabel: detailMode === "generator" ? "Setting" : "Field"
    detailAdjustable: detailMode === "generator"
    detailPaging: detailMode !== "generator"
    query: ""
    selectedEntry: null
    entries: ready ? matches : vaultState === "unavailable" ? [
        {
            id: "__retry__",
            name: "Retry Bitwarden",
            genericName: "Reconnect to the vault backend",
            icon: "view-refresh",
            kind: "action",
            key: ""
        }
    ] : [
        {
            id: "__authenticate__",
            name: vaultState === "unauthenticated" ? "Sign in to Bitwarden" : "Unlock Bitwarden",
            genericName: vaultState === "unauthenticated" ? "Choose sign-in method or server" : "Unlock or switch Bitwarden account",
            icon: "dialog-password",
            kind: "authentication",
            key: ""
        }
    ]

    detailsHelpBindings: vault.runtime ? detailMode === "generator" ? [
        {
            key: vault.runtime.shellHint("BitwardenGenerator.select"),
            action: "Select generator setting"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.adjust"),
            action: "Adjust selected setting"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.activate"),
            action: "Toggle selected option or increase selected value"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.generate"),
            action: "Generate new value"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.copy"),
            action: "Copy generated value"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.reveal"),
            action: "Show or conceal generated value"
        },
        {
            key: vault.runtime.shellHint("BitwardenGenerator.mode"),
            action: "Switch password and passphrase"
        }
    ] : [
        {
            key: vault.runtime.shellHint("BitwardenDetails.select"),
            action: "Select record field"
        },
        {
            key: vault.runtime.shellHint("BitwardenDetails.copy") + " / " + vault.runtime.shellHint("BitwardenDetails.copyAlternate"),
            action: "Copy selected field"
        },
        {
            key: vault.runtime.shellHint("BitwardenDetails.reveal"),
            action: "Reveal or hide selected sensitive field"
        },
        {
            key: vault.runtime.shellHint("BitwardenDetails.open"),
            action: "Open selected website field"
        },
        {
            key: vault.runtime.shellHint("BitwardenDetails.page"),
            action: "Scroll the record"
        }
    ] : []

    property bool visibleNow: false
    property bool workerEnabled: true
    property bool refreshFailed: false
    property bool refreshing: false
    property bool hasIndex: false
    property var detailEntry: null
    property string detailMode: "record"
    property var generatorOptions: ({})
    readonly property bool generatorReady: Object.keys(generatorOptions).length > 0
    property string generatorValue: ""
    property string generatorMessage: ""
    property bool generatorBusy: false
    property int generatorRequest: 0
    property int generatorCopyRequest: 0
    property int generatorSettingsRequest: 0
    property int generatorSettingsRefresh: 0
    property int currentDetail: 0
    property string vaultState: "loading"
    property string statusMessage: ""
    property string refreshQuery: ""
    property string matchesQuery: ""
    property int resumeStatusRequest: 0
    property var suspendedDetailEntry: null
    property var matches: []
    property int nextRequest: 0
    property int currentSearch: 0
    property int currentRefresh: 0
    property int authenticationRequest: 0
    property int authenticationPromptId: 0
    property int vaultTimeout: 0
    property bool saveFailed: false
    property bool authenticateOnEntry: false
    readonly property string timeoutLabel: vaultTimeout === 0 ? "Manual lock" : vaultTimeout === 300 ? "5 minutes" : vaultTimeout === 900 ? "15 minutes" : vaultTimeout === 3600 ? "1 hour" : vaultTimeout === 14400 ? "4 hours" : "Custom"
    property var pendingOperations: ({})
    readonly property bool ready: vaultState === "unlocked"

    Process {
        id: backendProcess
        command: vault.backend ? [vault.backend, "serve"] : []
        running: vault.workerEnabled && vault.backend.length > 0
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => vault.handleMessage(line)
        }
        onRunningChanged: {
            if (!running && vault.workerEnabled && vault.backend.length > 0) {
                vault.workerEnabled = false;
                vault.authenticationRequest = 0;
                vault.dismissAuthenticationPrompt();
                vault.pendingOperations = ({});
                vault.generatorSettingsRequest = 0;
                vault.generatorSettingsRefresh = 0;
                vault.generatorOptions = ({});
                vault.refreshing = false;
                vault.currentRefresh = 0;
                vault.currentSearch = 0;
                vault.matches = [];
                vault.hasIndex = false;
                vault.closeDetails();
                vault.saveFailed = false;
                vault.authenticateOnEntry = false;
                vault.vaultState = "unavailable";
                vault.statusMessage = "BITWARDEN BACKEND STOPPED";
            }
        }
    }

    Timer {
        interval: 5000
        repeat: true
        running: vault.visibleNow && vault.ready && !vault.refreshing && backendProcess.running
        onTriggered: vault.send("status")
    }

    Timer {
        // A dormant vault needs no continuous CLI polling. One check at the
        // selected deadline lets the backend enforce its own idle-time policy.
        interval: Math.max(1000, vault.vaultTimeout * 1000)
        repeat: true
        running: !vault.visibleNow && vault.ready && vault.vaultTimeout > 0 && backendProcess.running
        onTriggered: vault.send("status")
    }

    function dismissAuthenticationPrompt(): void {
        if (authenticationPromptId <= 0)
            return;
        promptDismissed(authenticationPromptId);
        authenticationPromptId = 0;
    }

    function retryBackend(): void {
        statusMessage = "CONNECTING TO BITWARDEN";
        if (!vault.backend)
            return;
        if (backendProcess.running) {
            send("status");
        } else {
            vaultState = "loading";
            workerEnabled = true;
        }
    }

    function utf8Length(value: string): int {
        // QML JavaScript has UTF-16 strings; the backend limits UTF-8 bytes.
        return encodeURIComponent(value).replace(/%[0-9A-F]{2}/g, "x").length;
    }

    function send(op: string, extras: var): int {
        if (!backendProcess.running)
            return -1;
        const request = Object.assign({
            id: nextRequest + 1,
            op: op
        }, extras || {});
        const payload = JSON.stringify(request);
        // Count the serialized line, not just the visible query: JSON escapes
        // control characters and can exceed the backend limit first.
        if ((["search", "refresh"].includes(op) && String(request.query || "").length > 2048) || utf8Length(payload) + 1 > 8192)
            return -2;
        nextRequest++;
        backendProcess.write(payload + "\n");
        return nextRequest;
    }

    function searchVault(): void {
        if (!ready)
            return;
        const id = send("search", {
            query: vault.query
        });
        currentSearch = id > 0 ? id : 0;
        if (id < 0)
            statusMessage = id === -2 ? "SEARCH QUERY TOO LONG" : "BITWARDEN UNAVAILABLE";
        else if (!matches.length)
            statusMessage = "SEARCHING VAULT";
    }

    function refreshVault(sync = false): void {
        if (!ready || refreshing)
            return;
        const id = send(sync ? "sync" : "refresh", {
            query: vault.query
        });
        if (id < 0) {
            currentRefresh = 0;
            refreshFailed = true;
            statusMessage = id === -2 ? "SEARCH QUERY TOO LONG" : "VAULT REFRESH FAILED";
            return;
        }
        refreshFailed = false;
        refreshing = true;
        refreshQuery = vault.query;
        currentRefresh = id;
        statusMessage = "REFRESHING VAULT";
    }

    onSelectedEntryChanged: {
        if (detailsOpen && detailEntry && (!selectedEntry || selectedEntry.id !== detailEntry.id))
            closeDetails();
    }

    onQueryChanged: {
        closeDetails();
        if (query !== matchesQuery) {
            // Never leave old-query results actionable.
            matches = [];
            currentSearch = 0;
        }
        searchVault();
    }

    function suspend(): void {
        suspendedDetailEntry = detailsOpen ? detailEntry : null;
        visibleNow = false;
        authenticateOnEntry = false;
        pendingOperations = ({});
        closeDetails();
    }

    function resume(): void {
        visibleNow = true;
        authenticateOnEntry = false;
        generatorSettingsRefresh = send("generator_settings");
        resumeStatusRequest = send("status");
        if (resumeStatusRequest < 0)
            statusMessage = "BITWARDEN UNAVAILABLE";
    }

    function entered(): void {
        generatorSettingsRefresh = send("generator_settings");
        suspendedDetailEntry = null;
        workerEnabled = true;
        visibleNow = true;
        authenticateOnEntry = true;
        refreshFailed = false;
        closeDetails();
        vaultState = backendProcess.running ? vaultState : backend ? "loading" : "unavailable";
        statusMessage = backend ? "" : "BITWARDEN BACKEND UNAVAILABLE";
        if (backendProcess.running) {
            if (ready)
                searchVault();
            else
                send("status");
        }
    }

    function leaving(): void {
        visibleNow = false;
        authenticateOnEntry = false;
        workerEnabled = true;
        refreshFailed = false;
        statusMessage = "";
        closeDetails();
        currentSearch = 0;
        resumeStatusRequest = 0;
        suspendedDetailEntry = null;
        authenticationRequest = 0;
        authenticationPromptId = 0;
        generatorSettingsRequest = 0;
        generatorSettingsRefresh = 0;
        pendingOperations = ({});
    }

    function closeDetails(): void {
        if (detailMode === "generator") {
            send("clear_generated");
            generatorRequest = 0;
            generatorCopyRequest = 0;
            generatorBusy = false;
            generatorValue = "";
            generatorMessage = "";
        }
        detailsOpen = false;
        detailData = null;
        detailEntry = null;
        currentDetail = 0;
        detailMode = "record";
        detailSource = "";
    }

    function setGeneratorOptions(options: var): void {
        if (!generatorReady || generatorBusy)
            return;
        const request = send("set_generator_settings", {
            options: options
        });
        if (request < 0) {
            generatorMessage = "SETTINGS NOT SAVED";
            return;
        }
        generatorSettingsRequest = request;
        generatorValue = "";
        generatorMessage = "";
        send("clear_generated");
        generatorOptions = options;
    }

    function generateValue(): void {
        if (!generatorReady || generatorBusy)
            return;
        const request = send("generate", {
            options: generatorOptions
        });
        if (request < 0) {
            generatorMessage = "GENERATOR UNAVAILABLE";
            return;
        }
        generatorRequest = request;
        generatorBusy = true;
        generatorValue = "";
        generatorMessage = "GENERATING";
    }

    function copyGenerated(): void {
        if (!generatorValue.length || generatorBusy)
            return;
        const request = send("copy_generated");
        generatorCopyRequest = request > 0 ? request : 0;
        generatorMessage = request > 0 ? "COPYING" : "COPY UNAVAILABLE";
    }

    function openDetails(entry: var): void {
        if (!ready || !entry || !entry.id)
            return;
        closeDetails();
        detailMode = "record";
        detailSource = Qt.resolvedUrl("BitwardenDetails.qml").toString();
        const id = send("details", {
            item: entry.id
        });
        if (id > 0) {
            detailEntry = entry;
            currentDetail = id;
            detailsOpen = true;
            statusMessage = "LOADING RECORD";
        }
    }

    function beginAuthentication(): void {
        if (vaultState === "unavailable" || authenticationRequest > 0)
            return;
        authenticateOnEntry = false;
        authenticationPromptId = 0;
        authenticationRequest = send("authenticate");
        if (authenticationRequest > 0)
            statusMessage = "AUTHENTICATING";
    }

    function authenticateIfNeeded(state: string): void {
        if (!authenticateOnEntry || !visibleNow)
            return;
        if (state === "unlocked") {
            authenticateOnEntry = false;
        } else if (state === "locked" || state === "unauthenticated") {
            authenticateOnEntry = false;
            vaultState = state;
            beginAuthentication();
        }
    }

    function respondToPrompt(promptId: int, value: string, cancelled: bool): void {
        if (promptId === -10) {
            if (!cancelled && ["0", "300", "900", "3600", "14400"].includes(value))
                send("set_timeout", {
                    seconds: Number(value)
                });
            return;
        }
        if (promptId === -11) {
            if (!cancelled && value === "yes")
                send("logout");
            return;
        }
        const result = send("prompt_reply", {
            prompt: promptId,
            value: cancelled ? "" : value,
            cancelled: cancelled
        });
        if (result > 0)
            pendingOperations[result] = {
                type: "prompt",
                prompt: promptId
            };
        if (result < 0) {
            // Reject the oversized value, but release the backend's waiting prompt.
            send("prompt_reply", {
                prompt: promptId,
                cancelled: true
            });
            statusMessage = result === -2 ? "INPUT TOO LONG · TRY AGAIN" : "AUTHENTICATION UNAVAILABLE";
        }
    }

    function lockVault(): void {
        if (!backendProcess.running)
            return;
        authenticateOnEntry = false;
        closeDetails();
        suspendedDetailEntry = null;
        currentSearch = 0;
        currentRefresh = 0;
        pendingOperations = ({});
        const id = send("lock");
        if (id > 0) {
            pendingOperations[id] = {
                type: "lock"
            };
            statusMessage = "LOCKING VAULT";
        }
    }

    function chooseTimeout(): void {
        promptRequested({
            id: -10,
            kind: "choice",
            title: "Vault timeout",
            choices: [
                {
                    value: "0",
                    label: "Manual lock only · keep after reboot"
                },
                {
                    value: "300",
                    label: "After 5 minutes"
                },
                {
                    value: "900",
                    label: "After 15 minutes"
                },
                {
                    value: "3600",
                    label: "After 1 hour"
                },
                {
                    value: "14400",
                    label: "After 4 hours"
                }
            ]
        });
    }

    function openCommand(action: string): bool {
        if (action !== "generator")
            return false;
        authenticateOnEntry = false;
        chooseGenerator();
        return true;
    }

    function chooseGenerator(): void {
        closeDetails();
        detailMode = "generator";
        detailSource = Qt.resolvedUrl("BitwardenGenerator.qml").toString();
        detailsOpen = true;
        if (!generatorReady)
            generatorSettingsRefresh = send("generator_settings");
    }

    function confirmSignOut(): void {
        promptRequested({
            id: -11,
            kind: "choice",
            title: "Sign out of Bitwarden?",
            choices: [
                {
                    value: "no",
                    label: "Keep account signed in"
                },
                {
                    value: "yes",
                    label: "Sign out"
                }
            ]
        });
    }

    function openWebsite(entry: var, keepOpen: bool, uriIndex = 0): void {
        if (!entry || !entry.id || !ready)
            return;
        const id = send("open", {
            item: entry.id,
            uriIndex: uriIndex
        });
        if (id >= 0)
            pendingOperations[id] = {
                type: "open",
                keepOpen: keepOpen
            };
    }

    function copyField(entry: var, field: string, keepOpen: bool): void {
        if (!entry || !entry.id || !ready)
            return;
        const id = send("copy", {
            item: entry.id,
            field: field
        });
        if (id < 0)
            return;
        pendingOperations[id] = {
            type: "copy",
            keepOpen: keepOpen
        };
        statusMessage = "COPYING SECURELY";
    }

    function actionsFor(entry): var {
        if (!entry)
            return [];
        const action = (id, label, icon) => ({
                    kind: "paletteAction",
                    action: id,
                    name: label,
                    genericName: entry.name,
                    icon: icon,
                    key: ""
                });
        if (entry.id === "__authenticate__")
            return [action("authenticate", vaultState === "unauthenticated" ? "Sign in to Bitwarden" : "Unlock Bitwarden", "dialog-password")];
        if (entry.id === "__refresh__")
            return [action("refresh", "Retry vault refresh", "view-refresh")];
        if (entry.id === "__retry__")
            return [action("retry", "Reconnect to Bitwarden", "view-refresh")];
        const available = [action("view", "View Details", "document-properties")];
        available.push(...(entry.fields || []).map(field => action(field.key, "Copy " + field.name, "edit-copy")));
        if (entry.url)
            available.push(action("open", "Open Website", "internet-web-browser"));
        available.push(action("refresh", "Refresh Vault", "view-refresh"));
        return available;
    }

    onActivated: (entry, keepOpen) => {
        if (entry.id === "__authenticate__") {
            beginAuthentication();
            return;
        }
        if (entry.id === "__refresh__") {
            refreshVault();
            return;
        }
        if (entry.id === "__retry__") {
            retryBackend();
            return;
        }
        openDetails(entry);
    }

    onActionExecuted: (entry, action, keepOpen) => {
        if (action === "authenticate") {
            beginAuthentication();
        } else if (action === "view") {
            openDetails(entry);
        } else if (entry && (entry.fields || []).some(field => field.key === action)) {
            copyField(entry, action, keepOpen);
        } else if (action === "open") {
            openWebsite(entry, keepOpen);
        } else if (action === "refresh") {
            refreshVault();
        } else if (action === "retry") {
            retryBackend();
        }
    }

    toolbarActions: [
        {
            title: "Sync",
            icon: "󰑐",
            action: "sync",
            actionId: "BitwardenView.sync"
        },
        {
            title: vault.timeoutLabel,
            icon: "󰔟",
            action: "timeout",
            actionId: "BitwardenView.timeout"
        },
        {
            title: "Generate",
            icon: "󰌆",
            action: "generate",
            actionId: "BitwardenView.generate"
        },
        {
            title: "Lock",
            icon: "󰌾",
            action: "lock",
            actionId: "BitwardenView.lock"
        },
        {
            title: "Sign out",
            icon: "󰍃",
            action: "logout",
            actionId: "BitwardenView.logout"
        }
    ].filter(entry => vault.ready || entry.action === "generate")
    toolbarHeight: 44
    onToolbarAction: action => {
        if (action === "sync")
            refreshVault(true);
        else if (action === "lock")
            lockVault();
        else if (action === "logout")
            confirmSignOut();
        else if (action === "timeout")
            chooseTimeout();
        else if (action === "generate")
            chooseGenerator();
    }

    function handleMessage(line: string): void {
        let message;
        try {
            message = JSON.parse(line);
        } catch (error) {
            statusMessage = "INVALID BACKEND RESPONSE";
            return;
        }
        if (!visibleNow && message.id !== currentRefresh && message.state !== "locked" && message.state !== "unauthenticated")
            return;
        if (message.event === "prompt") {
            if (authenticationRequest > 0 && message.prompt) {
                authenticationPromptId = message.prompt.id;
                promptRequested(message.prompt);
            }
            return;
        }
        if (message.id === generatorSettingsRequest && generatorSettingsRequest > 0) {
            generatorSettingsRequest = 0;
            if (message.ok !== true) {
                generatorMessage = "SETTINGS NOT SAVED";
                generatorSettingsRefresh = send("generator_settings");
            }
            return;
        }
        if (message.options && typeof message.options === "object") {
            if (message.id === generatorSettingsRefresh && generatorSettingsRequest === 0) {
                generatorOptions = message.options;
                generatorSettingsRefresh = 0;
            }
            return;
        }
        if (message.id === generatorRequest && generatorRequest > 0) {
            generatorRequest = 0;
            generatorBusy = false;
            generatorValue = message.ok === true && typeof message.value === "string" ? message.value : "";
            generatorMessage = message.ok === true ? "GENERATED" : "GENERATION FAILED";
            return;
        }
        if (message.id === generatorCopyRequest && generatorCopyRequest > 0) {
            generatorCopyRequest = 0;
            generatorMessage = message.ok === true ? "COPIED SECURELY" : "COPY FAILED";
            return;
        }
        if (message.timeout !== undefined)
            vaultTimeout = message.timeout;
        if (message.remembered === true)
            saveFailed = false;
        if (message.event === "ready" || message.event === "authentication") {
            if (message.event === "ready" && !generatorReady)
                generatorSettingsRefresh = send("generator_settings");
            if (message.event === "authentication" && message.result === "success")
                saveFailed = message.remembered === false;
            if (message.event === "authentication") {
                authenticationRequest = 0;
                dismissAuthenticationPrompt();
            }
            vaultState = message.state || "unavailable";
            if (ready) {
                if (hasIndex)
                    searchVault();
                else if (!refreshing)
                    refreshVault();
            } else {
                refreshFailed = false;
                if (detailMode !== "generator")
                    closeDetails();
                hasIndex = false;
                matches = [];
            }
            if (!ready || message.result === "cancelled" || message.result === "failed")
                statusMessage = message.result === "cancelled" ? "AUTHENTICATION CANCELLED" : message.result === "unsupported" ? "SIGN-IN METHOD UNSUPPORTED" : message.result === "server_updated" ? "SERVER UPDATED · SIGN IN AGAIN" : message.result === "signed_out" ? "SIGNED OUT · SIGN IN AGAIN" : message.result === "signed_in" ? "SIGNED IN · UNLOCK VAULT" : message.result === "timeout" ? "BITWARDEN AUTHENTICATION TIMED OUT" : message.result === "failed" ? "AUTHENTICATION FAILED" : vaultState === "unauthenticated" ? "SIGN-IN REQUIRED" : vaultState === "unavailable" ? "BITWARDEN UNAVAILABLE" : "UNLOCK REQUIRED";
            if (message.event === "ready")
                authenticateIfNeeded(vaultState);
            return;
        }
        if (message.event === "error") {
            statusMessage = "BITWARDEN UNAVAILABLE";
            return;
        }
        if (message.id === authenticationRequest && message.started === false) {
            authenticationRequest = 0;
            dismissAuthenticationPrompt();
            statusMessage = "AUTHENTICATION UNAVAILABLE";
            return;
        }
        if (message.state && message.state !== "unlocked") {
            vaultState = message.state;
            refreshFailed = false;
            refreshing = false;
            currentRefresh = 0;
            currentSearch = 0;
            if (detailMode !== "generator")
                closeDetails();
            hasIndex = false;
            matches = [];
            matchesQuery = "";
            suspendedDetailEntry = null;
        }
        if (message.id > 0 && message.state === "unauthenticated") {
            vaultState = "unauthenticated";
            matches = [];
        }
        if (message.id > 0 && message.id === resumeStatusRequest) {
            resumeStatusRequest = 0;
            if (message.state === "unlocked") {
                vaultState = "unlocked";
                searchVault();
                const resumeEntry = suspendedDetailEntry;
                suspendedDetailEntry = null;
                if (resumeEntry)
                    openDetails(resumeEntry);
            } else
                suspendedDetailEntry = null;
            return;
        }
        const pending = pendingOperations[message.id];
        if (pending) {
            delete pendingOperations[message.id];
            if (pending.type === "prompt" && !message.ok) {
                send("prompt_reply", {
                    prompt: pending.prompt,
                    cancelled: true
                });
                statusMessage = "AUTHENTICATION INPUT REJECTED";
            } else if (pending.type === "copy") {
                statusMessage = message.ok ? "COPIED SECURELY" : message.state && message.state !== "unlocked" ? "UNLOCK REQUIRED" : "COPY FAILED";
                if (message.ok && !pending.keepOpen)
                    vault.closeRequested();
            } else if (pending.type === "lock") {
                statusMessage = message.ok ? "VAULT LOCKED" : "LOCK FAILED · CHECK BITWARDEN";
            } else if (pending.type === "open") {
                if (message.ok) {
                    if (!pending.keepOpen)
                        vault.closeRequested();
                } else
                    statusMessage = "BROWSER UNAVAILABLE";
            }
            return;
        }
        if (message.id > 0 && message.id === currentDetail) {
            currentDetail = 0;
            if (message.ok && detailEntry && message.details && message.details.id === detailEntry.id) {
                detailData = message.details;
                statusMessage = "RECORD READY";
            } else {
                closeDetails();
                statusMessage = "RECORD UNAVAILABLE";
            }
            return;
        }
        if (message.id > 0 && message.id !== currentRefresh && message.id !== currentSearch && message.state === "unlocked" && !ready) {
            vaultState = "unlocked";
            refreshVault();
        }
        if (message.id > 0 && message.id === currentRefresh) {
            currentRefresh = 0;
            refreshing = false;
            refreshFailed = message.ok !== true && ready;
            if (refreshFailed)
                statusMessage = message.error === "Request too long" ? "SEARCH QUERY TOO LONG" : "REFRESH FAILED · USING SAVED RESULTS";
            else if (message.ok === true && message.state === "unlocked") {
                hasIndex = true;
                if (refreshQuery === vault.query) {
                    matches = message.items || [];
                    matchesQuery = vault.query;
                    statusMessage = "VAULT READY";
                } else {
                    searchVault();
                }
            }
        } else if (message.id > 0 && message.id === currentSearch) {
            if (message.error) {
                matches = [];
                statusMessage = message.error === "Request too long" ? "SEARCH QUERY TOO LONG" : "VAULT SEARCH FAILED";
            } else if (Array.isArray(message.items) && message.state === "unlocked") {
                matches = message.items;
                matchesQuery = vault.query;
                hasIndex = message.indexReady === true;
                statusMessage = "VAULT READY";
                if (message.stale && !refreshing && !refreshFailed)
                    refreshVault();
            }
        } else if (message.state === "locked" || message.state === "unauthenticated" || message.state === "unavailable")
            statusMessage = vaultState === "unauthenticated" ? "SIGN-IN REQUIRED" : vaultState === "locked" ? "UNLOCK REQUIRED" : "BITWARDEN UNAVAILABLE";
        if (message.state)
            authenticateIfNeeded(message.state);
    }
}
