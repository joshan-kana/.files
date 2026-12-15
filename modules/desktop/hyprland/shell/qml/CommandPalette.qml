pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtCore
import "Calculator.js" as Calculator
import "SymbolLibrary.js" as SymbolLibrary
import "PaletteUtilities.js" as PaletteUtilities

Item {
    id: palette
    // Pre-constructed content hosted by the single permanent modal layer.
    property var screen: null

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    // Registered destinations share the root palette's search and action UI.
    // Their implementation is loaded only when the destination is entered.
    property var viewRegistrations: []
    property string activeViewId: ""
    property var externalPrompt: null
    property int focusReturnGeneration: 0
    readonly property bool promptActive: !!externalPrompt
    property bool viewDirectEntry: false
    property bool viewActionDirectEntry: false
    property string pendingViewAction: ""
    property int clipboardHistoryCount: -1
    property string rootQuery: ""
    property string rootSelection: ""
    property var activatedViews: ({})
    property bool suspended: false
    property bool suspendedResultsFocus: false
    property real suspendedScrollY: 0
    property int suspendedResultIndex: -1
    readonly property var activeView: registeredViewItem(activeViewId)
    readonly property bool nested: activeViewId.length > 0

    function registeredViewItem(id: string): var {
        const index = (viewRegistrations || []).findIndex(entry => entry.id === id);
        const loader = index >= 0 ? registeredLoaders.itemAt(index) : null;
        return loader ? loader.item : null;
    }

    function applyViewAction(id: string): void {
        if (activeViewId !== id || !pendingViewAction)
            return;
        const view = registeredViewItem(id);
        if (!view)
            return;
        const action = pendingViewAction;
        pendingViewAction = "";
        if (!view.openCommand(action))
            copyFeedback = "ACTION UNAVAILABLE";
    }

    function settleViewSelection(): void {
        // A destination may expose entries immediately, before ListView has
        // completed its first model/layout pass.
        if (open && nested && !actionMode && results.currentIndex < 0 && displayedModel.values.length > 0)
            results.currentIndex = 0;
    }

    function registeredView(id: string): var {
        return (viewRegistrations || []).find(item => item.id === id) || null;
    }

    function handleHelpKey(key: int, modifiers: int, repeated: bool): void {
        if (key === runtime.shellKeyCode("palette", "Escape") || runtime.shellMatchesHint("CommandPalette.help", key, modifiers)) {
            if (!repeated)
                dismissOrReset();
        } else if (runtime.shellNavigates("palette", "down", key, "all", modifiers)) {
            paletteHelp.scrollHints(1);
        } else if (runtime.shellNavigates("palette", "up", key, "all", modifiers)) {
            paletteHelp.scrollHints(-1);
        } else if (key === runtime.shellKeyCode("palette", "PageDown") || key === runtime.shellKeyCode("palette", "D")) {
            paletteHelp.scrollHints(4);
        } else if (key === runtime.shellKeyCode("palette", "PageUp") || key === runtime.shellKeyCode("palette", "U")) {
            paletteHelp.scrollHints(-4);
        }
    }

    function activateToolbarHint(key: int, modifiers: int): bool {
        if (!nestedToolbar.visible || !activeView)
            return false;
        for (const action of activeView.toolbarActions) {
            if (action.actionId && runtime.shellMatchesHint(action.actionId, key, modifiers)) {
                activeView.toolbarAction(action.action);
                return true;
            }
        }
        return false;
    }

    function reconcileViewActions(): void {
        if (!nested || !actionMode || !activeView)
            return;
        const entries = activeView.entries;
        const target = actionTarget ? entries.find(entry => identity(entry) === identity(actionTarget)) : null;
        if (!target) {
            leaveActions();
            return;
        }
        const actions = optionsFor(target);
        if (actions.length === 0) {
            leaveActions();
            return;
        }
        const selected = displayedModel.values[results.currentIndex];
        actionTarget = target;
        if (JSON.stringify(actions) !== JSON.stringify(actionEntries)) {
            actionEntries = actions;
            const index = selected ? displayedModel.values.findIndex(entry => entry.action === selected.action) : -1;
            results.currentIndex = index >= 0 ? index : displayedModel.values.length > 0 ? 0 : -1;
        }
    }

    function enterView(id: string, direct: bool, viewAction = ""): void {
        if (promptActive)
            return;
        const registration = registeredView(id);
        if (!registration || !registration.view)
            return;
        if (open && activeViewId === id && direct) {
            hide();
            return;
        }
        if (nested && activeView)
            activeView.leaving();
        externalPrompt = null;
        if (!open)
            show();
        else
            invalidateInteraction();
        if (!nested) {
            rootQuery = search.text;
            rootSelection = selectionIdentity;
        }
        actionMode = false;
        parameterTarget = null;
        actionEntries = [];
        pendingPreviewRequestId = 0;
        queuedFileQuery = "";
        queuedSymbolQuery = "";
        localResults = [];
        symbolResults = [];
        fileSearchDebounce.stop();
        symbolSearchDebounce.stop();
        fileSocketReconnect.stop();
        indexSocket.connected = false;
        activeViewId = id;
        pendingViewAction = viewAction;
        viewActionDirectEntry = viewAction.length > 0;
        if (id === "clipboard")
            clipboardHistoryCount = -1;
        viewDirectEntry = direct;
        activatedViews = Object.assign({}, activatedViews, {
            [id]: true
        });
        if (activeView) {
            activeView.entered();
            Qt.callLater(palette.settleViewSelection);
        }
        copyFeedback = "";
        selectionIdentity = "";
        search.text = "";
        results.currentIndex = -1;
        search.forceActiveFocus();
        if (pendingViewAction)
            Qt.callLater(() => palette.applyViewAction(id));
    }

    function leaveView(): void {
        if (!nested)
            return;
        if (activeViewId === "clipboard")
            clipboardHistoryCount = -1;
        if (activeView)
            activeView.leaving();
        pendingViewAction = "";
        viewActionDirectEntry = false;
        externalPrompt = null;
        activeViewId = "";
        actionMode = false;
        actionEntries = [];
        actionTarget = null;
        search.text = rootQuery;
        selectionIdentity = rootSelection;
        results.currentIndex = resultModel.values.findIndex(item => identity(item) === rootSelection);
        if (results.currentIndex < 0)
            results.currentIndex = resultModel.values.length > 0 ? 0 : -1;
        queueFileSearch();
        queueSymbolSearch();
        search.forceActiveFocus();
    }

    Repeater {
        id: registeredLoaders
        model: palette.viewRegistrations
        delegate: Loader {
            id: providerLoader
            required property var modelData
            readonly property string providerId: modelData.id
            active: palette.activeViewId === providerId || (modelData.keepAlive === true && !!palette.activatedViews[providerId])
            source: modelData.view || ""
            onLoaded: {
                if (!item)
                    return;
                item.runtime = palette.runtime;
                item.theme = palette.theme;
                item.motion = palette.motion;
                item.backend = modelData.backend || "";
                if (palette.activeViewId === providerId) {
                    item.query = search.text;
                    item.entered();
                    results.currentIndex = item.entries.length > 0 ? 0 : -1;
                    Qt.callLater(palette.settleViewSelection);
                    Qt.callLater(() => palette.applyViewAction(providerId));
                    search.forceActiveFocus();
                }
            }
            onStatusChanged: {
                if (status === Loader.Error && palette.activeViewId === providerId)
                    palette.copyFeedback = "VIEW UNAVAILABLE";
            }
        }
    }

    Connections {
        target: palette.activeView
        ignoreUnknownSignals: true
        function onCloseRequested(): void {
            palette.hide();
        }
        function onPromptRequested(prompt): void {
            if (palette.open && palette.nested && prompt && Number.isInteger(prompt.id)) {
                palette.focusReturnGeneration++;
                palette.externalPrompt = prompt;
            }
        }
        function onPromptDismissed(promptId: int): void {
            if (!palette.externalPrompt || palette.externalPrompt.id !== promptId || !palette.open)
                return;
            const preferResults = palette.navigationResultsFocus;
            const owner = palette.activeView;
            const interaction = palette.interactionGeneration;
            palette.externalPrompt = null;
            palette.queueFocusReturn(preferResults, owner, interaction);
        }
        function onEntriesChanged(): void {
            if (!palette.nested)
                return;
            const entries = palette.activeView ? palette.activeView.entries : [];
            if (palette.actionMode) {
                palette.reconcileViewActions();
                return;
            }
            if (!entries || entries.length === 0)
                results.currentIndex = -1;
            else if (results.currentIndex < 0 || results.currentIndex >= entries.length)
                results.currentIndex = 0;
            if (palette.activeView)
                palette.activeView.selectedEntry = results.currentIndex >= 0 && results.currentIndex < entries.length ? entries[results.currentIndex] : null;
        }
        function onHistoryEntriesChanged(): void {
            if (palette.activeViewId === "clipboard")
                palette.clipboardHistoryCount = palette.activeView.historyEntries.length;
        }
        function onActionsChanged(): void {
            palette.reconcileViewActions();
        }
    }

    property bool audioAvailable: false
    property bool brightnessAvailable: false
    property var commands: []
    // Scope selection is local to the launcher; global key assignments live in the compositor registry.
    property string searchScope: "unified"
    readonly property color scopeAccent: theme.roleColor(searchScope === "unified" ? "warmth" : searchScope === "apps" ? "connectivity" : searchScope === "actions" ? "positive" : "audio")
    signal commandTriggered(string commandId)
    signal argumentCommandTriggered(string commandId, string argument)

    property bool actionMode: false
    property bool navigationResultsFocus: false
    property var actionTarget: null
    property var actionEntries: []
    property string actionQuery: ""

    ContextActionModel {
        id: contextActions
        actions: palette.actionEntries
        query: palette.actionQuery
    }
    property var parameterTarget: null
    property string priorQuery: ""
    property string selectionIdentity: ""
    // Refresh declared providers after the runtime configuration is reloaded.
    property var quicklinks: []
    property var defaultSnippets: []
    property var userSnippets: null
    readonly property var snippets: userSnippets === null ? defaultSnippets : userSnippets

    function refreshDeclaredProviders(): void {
        quicklinks = PaletteUtilities.parseQuicklinks(JSON.stringify(runtime.paletteQuicklinks || []));
        defaultSnippets = PaletteUtilities.parseSnippets(JSON.stringify(runtime.paletteSnippets || []));
    }

    Connections {
        target: palette.runtime.configFile
        function onLoaded(): void {
            palette.refreshDeclaredProviders();
        }
    }

    Component.onCompleted: {
        refreshDeclaredProviders();
    }
    readonly property var indexedSnippets: snippets.map(item => indexSearchEntry(Object.assign({}, item)))

    Settings {
        id: launcherPreferences
        location: "file://" + (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/desktop-shell/palette.ini"
        category: "Launcher"
        property string favourites: "[]"
        property bool rememberRecent: true
    }

    Settings {
        id: usageHistory
        location: "file://" + (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/desktop-shell/palette.ini"
        category: "Usage"
        property string recent: "[]"
    }

    readonly property var favouriteKeys: parsePreferenceKeys(launcherPreferences.favourites)
    readonly property var recentKeys: parsePreferenceKeys(usageHistory.recent)
    readonly property bool rememberRecents: launcherPreferences.rememberRecent

    function parsePreferenceKeys(value: string): var {
        try {
            const parsed = JSON.parse(value);
            return Array.isArray(parsed) ? parsed.filter(key => typeof key === "string").slice(0, 80) : [];
        } catch (error) {
            return [];
        }
    }

    function isFavourite(entry: var): bool {
        return favouriteKeys.includes(identity(entry));
    }

    function toggleFavourite(entry: var): void {
        const key = identity(entry);
        if (!["command", "application", "quicklink"].includes(entry.kind) || !key)
            return;
        launcherPreferences.favourites = JSON.stringify(isFavourite(entry) ? favouriteKeys.filter(current => current !== key) : [...favouriteKeys, key].slice(-60));
    }

    function rememberEntry(entry: var): void {
        if (!rememberRecents || !entry || !["command", "application", "quicklink"].includes(entry.kind))
            return;
        const key = identity(entry);
        usageHistory.recent = JSON.stringify([key, ...recentKeys.filter(current => current !== key)].slice(0, 30));
    }
    property var localResults: []
    property var symbolResults: []
    property string queuedFileQuery: ""
    property string queuedSymbolQuery: ""
    readonly property var indexedQuicklinks: quicklinks.map(link => indexSearchEntry(Object.assign({}, link)))
    readonly property var indexedWindows: Hyprland.toplevels.values.filter(win => win && win.workspace && win.workspace.id > 0 && (win.lastIpcObject || {}).address).map(win => indexSearchEntry({
            kind: "window",
            name: win.title || (win.lastIpcObject || {}).class || "Window",
            genericName: (win.lastIpcObject || {}).class + " · Workspace " + win.workspace.id,
            icon: (win.lastIpcObject || {}).class || "window",
            key: "",
            toplevel: win,
            address: String((win.lastIpcObject || {}).address),
            keywords: ["window", "switch", "focus"]
        }))
    readonly property var indexedWorkspaces: Array.from({
        length: 10
    }, (_, index) => index + 1).map(id => indexSearchEntry({
            kind: "workspace",
            name: "Workspace " + id,
            genericName: "Switch to workspace " + id,
            icon: "view-grid",
            key: "",
            workspaceId: id,
            keywords: ["desktop", "switch", "workspace"]
        }))

    function chooseScope(scope: string): void {
        if (nested || actionMode || parameterTarget || !["unified", "apps", "actions", "emoji"].includes(scope))
            return;
        invalidateInteraction();
        searchScope = scope;
        actionMode = false;
        parameterTarget = null;
        queueFileSearch();
        queueSymbolSearch();
        results.currentIndex = resultModel.values.length > 0 ? 0 : -1;
        search.forceActiveFocus();
    }

    function queueFocusReturn(preferResults: bool, owner: var, interaction: int): void {
        const generation = ++focusReturnGeneration;
        Qt.callLater(() => {
            if (generation === focusReturnGeneration && interaction === interactionGeneration && activeView === owner && !helpOpen)
                restoreNavigationFocus(preferResults);
        });
    }

    function restoreNavigationFocus(preferResults: bool): void {
        if (!open || promptActive)
            return;
        if (nested && activeView && activeView.detailsOpen) {
            if (nestedDetails.item)
                nestedDetails.item.forceActiveFocus();
        } else if (preferResults && results.visible && (displayedModel.values.length > 0 || nestedToolbar.visible)) {
            results.forceActiveFocus();
        } else {
            search.forceActiveFocus();
        }
    }

    function dismissOrReset(): void {
        if (helpOpen) {
            helpOpen = false;
            if (nested && activeView && activeView.detailsOpen && nestedDetails.item)
                nestedDetails.item.forceActiveFocus();
            else if (helpResultsFocus)
                results.forceActiveFocus();
            else
                search.forceActiveFocus();
            return;
        }
        if (nested && activeView && activeView.detailsOpen) {
            if (detailKeyboardOwner.releaseNestedFocus())
                return;
            const preferResults = navigationResultsFocus;
            activeView.closeDetails();
            if (viewActionDirectEntry) {
                if (viewDirectEntry)
                    hide();
                else
                    leaveView();
            } else {
                restoreNavigationFocus(preferResults);
            }
            return;
        }
        if (actionMode) {
            toggleActions();
            return;
        }
        if (parameterTarget) {
            invalidateInteraction();
            parameterTarget = null;
            search.text = priorQuery;
            search.forceActiveFocus();
            return;
        }
        if (nested) {
            if (viewDirectEntry)
                hide();
            else
                leaveView();
            return;
        }
        // Dismissal never changes the selected search scope. When reopened,
        // the last selected category is still active.
        hide();
    }

    property bool open: false
    property bool closing: false
    property bool helpOpen: false
    property bool helpResultsFocus: false
    onHelpOpenChanged: {
        if (helpOpen) {
            helpResultsFocus = results.activeFocus;
            Qt.callLater(() => {
                if (helpOpen)
                    paletteHelp.forceActiveFocus();
            });
        }
    }

    property bool copyOnSuccessClose: false
    property string copyFeedback: ""
    property var unicodeEntries: []

    // Rebuild these indexes only when desktop entries or registered actions
    // change, not once per typed character or scope selection.
    readonly property var indexedCommands: (commands || []).concat((viewRegistrations || []).filter(view => view.id !== "clipboard").map(view => (view.commandId ? [
                {
                    id: view.commandId,
                    name: view.title,
                    description: "Open " + view.title,
                    icon: view.icon || "system-run",
                    keywords: view.keywords || []
                }
            ] : []).concat((view.commands || []).map(command => ({
                    id: command.id,
                    name: command.title,
                    description: command.description || command.title,
                    icon: command.icon || view.icon || "system-run",
                    keywords: command.keywords || []
                })))).reduce((items, group) => items.concat(group), [])).map(command => indexSearchEntry({
            kind: "command",
            name: command.name,
            genericName: command.description || "Desktop action",
            icon: command.icon || "system-run",
            glyph: command.glyph || "",
            glyphFont: command.glyph ? "Symbols Nerd Font" : "",
            key: palette.runtime.shortcut(command.id),
            commandId: command.id,
            parameterMode: command.parameterMode || "",
            keywords: command.keywords || []
        }))
    readonly property var indexedApplications: [...DesktopEntries.applications.values].map(entry => indexSearchEntry({
            kind: "application",
            name: entry.name,
            genericName: entry.genericName || entry.comment || "Application",
            icon: entry.icon || "application-x-executable",
            key: "",
            desktopEntry: entry,
            keywords: entry.keywords || []
        }))

    function indexSearchEntry(entry): var {
        entry.searchName = entry.name.toLowerCase();
        entry.searchGeneric = (entry.genericName || "").toLowerCase();
        entry.searchWords = entry.searchName.split(/\s+/);
        entry.searchKeywords = entry.keywords.map(keyword => keyword.toLowerCase());
        entry.searchBinding = (entry.key || "").toLowerCase();
        return entry;
    }

    FileView {
        id: snippetsFile
        path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/desktop-shell/snippets.json"
        blockLoading: false
        printErrors: false
        watchChanges: true
        onLoaded: palette.userSnippets = PaletteUtilities.parseSnippets(text())
        onLoadedChanged: {
            if (!loaded)
                palette.userSnippets = null;
        }
        onFileChanged: reload()
    }

    property int fileRequestId: 0
    property int pendingFileRequestId: 0
    property int pendingSymbolRequestId: 0
    property int pendingPreviewRequestId: 0
    property bool pendingFileOpenWith: false
    property var pendingClipboardLink: null
    property bool pendingQuicklinkKeepOpen: false
    property int interactionGeneration: 0
    property int clipboardGeneration: -1
    property int browserGeneration: -1
    property bool clipboardPending: false
    property bool browserPending: false
    property int fileOpenWithGeneration: -1
    property int calculationGeneration: -1

    Socket {
        id: indexSocket
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/desktop-shell-palette.sock"
        connected: false

        parser: SplitParser {
            onRead: message => palette.onFileSocketMessage(message)
        }

        onConnectionStateChanged: {
            if (connected && palette.open && !palette.nested) {
                if (palette.queuedFileQuery)
                    palette.runFileSearch();
                if (palette.queuedSymbolQuery)
                    palette.runSymbolSearch();
            }
        }

        onError: error => {
            connected = false;
            if (palette.open && !palette.nested && (palette.queuedFileQuery || palette.queuedSymbolQuery))
                fileSocketReconnect.restart();
        }
    }

    Timer {
        id: fileSocketReconnect
        interval: 750
        onTriggered: {
            if (palette.open && !palette.nested && (palette.queuedFileQuery || palette.queuedSymbolQuery))
                indexSocket.connected = true;
        }
    }

    Timer {
        id: fileSearchDebounce
        interval: 50
        onTriggered: palette.runFileSearch()
    }
    Timer {
        id: symbolSearchDebounce
        interval: 80
        onTriggered: palette.runSymbolSearch()
    }

    function onFileSocketMessage(message: string): void {
        try {
            const response = JSON.parse(message);
            if (response.event === "updated") {
                if (open && queuedFileQuery)
                    fileSearchDebounce.restart();
                return;
            }
            if (open && !nested && !actionMode && response.id === pendingSymbolRequestId && queuedSymbolQuery === search.text.trim() && ["unified", "emoji"].includes(searchScope) && !parameterTarget) {
                symbolResults = Array.isArray(response.symbols) ? response.symbols.slice(0, 48) : [];
                return;
            }
            if (open && actionMode && response.id === pendingPreviewRequestId) {
                actionEntries = previewActions(response.info);
                results.currentIndex = 0;
                return;
            }
            if (!open || nested || response.id !== pendingFileRequestId || queuedFileQuery !== search.text.trim() || searchScope !== "unified" || parameterTarget)
                return;
            localResults = Array.isArray(response.items) ? response.items : [];
        } catch (error) {
            console.warn("palette: unexpected index response", error);
        }
    }

    function previewActions(info: var): var {
        const actions = [
            {
                kind: "paletteAction",
                action: "back",
                name: "Back to File Actions",
                genericName: "Return to contextual operations",
                icon: "go-previous",
                key: palette.runtime.shellHint("CommandPalette.confirm") + " BACK"
            }
        ];
        if (!info) {
            actions.push({
                kind: "paletteInfo",
                name: "Preview Unavailable",
                genericName: "File not indexed, missing or inaccessible",
                icon: "dialog-warning",
                key: ""
            });
            return actions;
        }
        actions.push({
            kind: "paletteInfo",
            name: info.type,
            genericName: info.modified + (info.size === null ? "" : " · " + info.size + " bytes"),
            icon: "document-properties",
            key: ""
        });
        if (info.excerpt)
            actions.push({
                kind: "paletteInfo",
                name: "Text Preview",
                genericName: info.excerpt,
                icon: "text-x-generic",
                key: ""
            });
        return actions;
    }

    function leaveActions(): void {
        const target = actionTarget;
        actionMode = false;
        actionTarget = null;
        actionEntries = [];
        actionQuery = "";
        if (target)
            selectionIdentity = identity(target);
        search.text = priorQuery;
        results.currentIndex = target ? Math.max(0, resultModel.values.findIndex(item => identity(item) === identity(target))) : 0;
    }

    function toggleActions(): void {
        if (actionMode) {
            const preferResults = navigationResultsFocus;
            leaveActions();
            restoreNavigationFocus(preferResults);
        } else
            openActions();
    }

    function requestFilePreview(entry: var): void {
        actionTarget = entry;
        actionMode = true;
        actionQuery = "";
        search.text = "";
        actionEntries = [
            {
                kind: "paletteInfo",
                name: "Loading Preview…",
                genericName: entry.path,
                icon: "document-properties",
                key: ""
            }
        ];
        results.currentIndex = 0;
        if (!indexSocket.connected) {
            actionEntries = previewActions(null);
            return;
        }
        pendingPreviewRequestId = ++fileRequestId;
        indexSocket.write(JSON.stringify({
            id: pendingPreviewRequestId,
            inspect: entry.path
        }) + "\n");
    }

    function queueFileSearch(clearResults = true): void {
        if (clearResults)
            localResults = [];
        queuedFileQuery = open && !nested && searchScope === "unified" && !parameterTarget && search.text.trim().length >= 2 ? search.text.trim() : "";
        if (!queuedFileQuery) {
            fileSearchDebounce.stop();
            return;
        }
        if (!indexSocket.connected)
            indexSocket.connected = true;
        else
            fileSearchDebounce.restart();
    }

    function queueSymbolSearch(clearResults = true): void {
        if (clearResults)
            symbolResults = [];
        queuedSymbolQuery = open && !nested && ["unified", "emoji"].includes(searchScope) && !parameterTarget && search.text.trim().length >= 2 ? search.text.trim() : "";
        if (!queuedSymbolQuery) {
            symbolSearchDebounce.stop();
            return;
        }
        if (!indexSocket.connected)
            indexSocket.connected = true;
        else
            symbolSearchDebounce.restart();
    }

    function runSymbolSearch(): void {
        if (!open || nested || !queuedSymbolQuery)
            return;
        if (!indexSocket.connected) {
            indexSocket.connected = true;
            return;
        }
        pendingSymbolRequestId = ++fileRequestId;
        indexSocket.write(JSON.stringify({
            id: pendingSymbolRequestId,
            symbols: queuedSymbolQuery
        }) + "\n");
    }

    function runFileSearch(): void {
        if (!open || nested || !queuedFileQuery)
            return;
        if (!indexSocket.connected) {
            indexSocket.connected = true;
            return;
        }
        pendingFileRequestId = ++fileRequestId;
        indexSocket.write(JSON.stringify({
            id: pendingFileRequestId,
            query: queuedFileQuery
        }) + "\n");
    }

    FileView {
        id: unicodeData
        path: palette.runtime.emojiTest
        blockLoading: false
        onLoadedChanged: {
            if (loaded)
                palette.unicodeEntries = SymbolLibrary.parseUnicode(text());
        }
    }

    StdioCollector {
        id: quicklinkClipboardOutput
    }

    Process {
        id: quicklinkClipboardRead
        stdout: quicklinkClipboardOutput
        onExited: (exitCode, exitStatus) => {
            const link = palette.pendingClipboardLink;
            const current = palette.open && palette.clipboardGeneration === palette.interactionGeneration && palette.parameterTarget === link;
            palette.clipboardPending = false;
            palette.pendingClipboardLink = null;
            if (!current)
                return;
            if (exitCode !== 0 || !link) {
                palette.copyFeedback = "TEXT CLIPBOARD UNAVAILABLE";
                return;
            }
            const url = PaletteUtilities.linkUrl(link.urlTemplate, link.parameter, quicklinkClipboardOutput.text);
            if (!url) {
                palette.copyFeedback = "INVALID WEBSITE SEARCH";
                return;
            }
            palette.openQuicklinkUrl(link, url, palette.pendingQuicklinkKeepOpen);
        }
    }

    Process {
        id: quicklinkBrowserProcess
        onExited: (exitCode, exitStatus) => {
            const current = palette.open && palette.browserGeneration === palette.interactionGeneration;
            palette.browserPending = false;
            if (!current)
                return;
            if (exitCode === 0) {
                palette.copyFeedback = "LAUNCH REQUEST SENT";
                if (!palette.pendingQuicklinkKeepOpen)
                    palette.hide();
            } else
                palette.copyFeedback = "BROWSER UNAVAILABLE";
        }
    }

    Process {
        id: fileOpenWithProcess
        onExited: (exitCode, exitStatus) => {
            palette.pendingFileOpenWith = false;
            if (!palette.open || palette.fileOpenWithGeneration !== palette.interactionGeneration)
                return;
            palette.copyFeedback = exitCode === 0 ? "LAUNCH REQUEST SENT" : "OPEN FAILED";
            if (exitCode === 0)
                palette.hide();
        }
    }

    property string pendingCopyText: ""
    Process {
        id: calculationCopy
        stdinEnabled: true
        onRunningChanged: {
            if (running)
                Qt.callLater(() => {
                    if (calculationCopy.running) {
                        calculationCopy.write(palette.pendingCopyText);
                        calculationCopy.stdinEnabled = false;
                    }
                });
        }
        onExited: (exitCode, exitStatus) => {
            palette.pendingCopyText = "";
            if (!palette.open || palette.calculationGeneration !== palette.interactionGeneration)
                return;
            palette.copyFeedback = exitCode === 0 ? "COPIED" : "COPY FAILED";
            if (exitCode === 0 && palette.copyOnSuccessClose)
                palette.hide();
        }
    }

    visible: open || closing

    anchors.fill: parent

    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.closeAll")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open
        onActivated: palette.hide()
    }

    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.help")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open && !palette.promptActive && !search.activeFocus
        onActivated: {
            if (palette.helpOpen)
                palette.dismissOrReset();
            else
                palette.helpOpen = true;
        }
    }

    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.unified")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open && !palette.promptActive && !palette.helpOpen
        onActivated: palette.chooseScope("unified")
    }
    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.apps")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open && !palette.promptActive && !palette.helpOpen
        onActivated: palette.chooseScope("apps")
    }
    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.actions")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open && !palette.promptActive && !palette.helpOpen
        onActivated: palette.chooseScope("actions")
    }
    Shortcut {
        sequence: palette.runtime.shellSequence("CommandPalette.emoji")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: palette.open && !palette.promptActive && !palette.helpOpen
        onActivated: palette.chooseScope("emoji")
    }

    Timer {
        id: closeTimer
        // Keep the layer surface alive until the longer card scale finishes.
        interval: motion.normal + (motion.enabled ? 24 : 0)
        onTriggered: {
            palette.closing = false;
            if (!palette.open && !palette.suspended && palette.nested)
                palette.leaveView();
            // The layer remains until exit animation completion.
        }
    }

    ScriptModel {
        id: displayedModel
        values: palette.actionMode ? contextActions.matches : resultModel.values
        onValuesChanged: {
            if (!palette.open)
                return;
            if (values.length === 0) {
                results.currentIndex = -1;
                results.positionViewAtBeginning();
                if (results.activeFocus && !nestedToolbar.visible)
                    search.forceActiveFocus();
                return;
            }
            const retained = palette.selectionIdentity && !palette.actionMode ? values.findIndex(item => palette.identity(item) === palette.selectionIdentity) : -1;
            results.currentIndex = retained >= 0 ? retained : Math.max(0, Math.min(results.currentIndex, values.length - 1));
        }
    }

    ScriptModel {
        id: resultModel
        values: palette.filteredItems()
        // Partial expressions and rapidly changing search modes can have no
        // matches. Select a new valid result as soon as the model changes,
        // rather than leaving Enter targeted at the stale empty model.
        onValuesChanged: {
            if (!palette.open || palette.actionMode)
                return;
            if (values.length === 0)
                results.currentIndex = -1;
            else if (results.currentIndex < 0 || results.currentIndex >= values.length)
                results.currentIndex = 0;
        }
    }

    function subsequencePenalty(haystack: string, query: string): int {
        let offset = 0;
        let previous = -1;
        let penalty = 0;
        for (let i = 0; i < query.length; i++) {
            const position = haystack.indexOf(query[i], offset);
            if (position < 0)
                return 10000;
            if (previous < 0)
                penalty += position * 3;
            else
                penalty += (position - previous - 1) * 2;
            previous = position;
            offset = position + 1;
        }
        return penalty + Math.min(40, haystack.length - query.length);
    }

    function score(item, query): int {
        const name = item.searchName;
        const generic = item.searchGeneric;
        const keywords = item.searchKeywords;
        const binding = item.searchBinding;
        if (name === query)
            return 0;
        if (name.startsWith(query))
            return 10;
        if (item.searchWords.some(word => word.startsWith(query)))
            return 15;
        if (name.includes(query))
            return 20;
        if (keywords.some(keyword => keyword === query))
            return 25;
        if (keywords.some(keyword => keyword.startsWith(query)))
            return 30;
        if (generic.startsWith(query))
            return 35;
        if (generic.includes(query))
            return 40;
        if (keywords.some(keyword => keyword.includes(query)))
            return 45;
        if (binding.includes(query))
            return 50;
        if (query.length < 2)
            return 10000;
        return Math.min(100 + subsequencePenalty(name, query), 180 + subsequencePenalty(generic, query));
    }

    function matchingSymbols(query: string): var {
        const local = SymbolLibrary.search(query, unicodeEntries);
        const known = new Set(local.map(entry => entry.glyph));
        return local.concat(symbolResults.filter(entry => entry && entry.kind === "symbol" && !known.has(entry.glyph))).slice(0, 64);
    }

    function filteredItems(): var {
        const rawQuery = search.text.trim();
        const query = rawQuery.toLowerCase();
        if (parameterTarget) {
            if (parameterTarget.parameterMode === "openWith") {
                const apps = indexedApplications;
                return (rawQuery ? apps.filter(app => score(app, query) < 10000).sort((a, b) => score(a, query) - score(b, query)) : apps).slice(0, 100);
            }
            if (parameterTarget.parameterMode === "confirm" || parameterTarget.parameterMode === "confirmClipboard")
                return [
                    {
                        kind: "argument",
                        name: "Confirm " + parameterTarget.name,
                        genericName: parameterTarget.parameterMode === "confirmClipboard" ? "Send clipboard to " + (parameterTarget.urlTemplate.match(/^https?:\/\/([^/?#]+)/) || ["", "this website"])[1] + " · " + palette.runtime.shellHint("CommandPalette.back") + " to cancel" : palette.runtime.shellHint("CommandPalette.confirm") + " to confirm · " + palette.runtime.shellHint("CommandPalette.back") + " to cancel",
                        icon: "dialog-warning",
                        key: palette.runtime.shellHint("CommandPalette.confirm") + " CONFIRM"
                    }
                ];
            if (!rawQuery)
                return [];
            if (parameterTarget.parameterMode === "search")
                return [PaletteUtilities.quicklinkResult(parameterTarget, parameterTarget.alias + " " + rawQuery)];
            if (parameterTarget.parameterMode === "move")
                return [
                    {
                        kind: "argument",
                        name: "Move to workspace " + rawQuery,
                        genericName: "Workspace 1–10",
                        icon: "view-grid",
                        key: palette.runtime.shellHint("CommandPalette.confirm") + " MOVE"
                    }
                ];
            return [
                {
                    kind: "argument",
                    name: "Set " + parameterTarget.name + " to " + rawQuery + "%",
                    genericName: "Enter a percentage (0–100)",
                    icon: "preferences-system",
                    key: palette.runtime.shellHint("CommandPalette.confirm") + " SET"
                }
            ];
        }

        if (nested)
            return activeView ? (activeView.entries || []) : [];
        if (searchScope === "emoji")
            return matchingSymbols(query);

        if (searchScope === "unified") {
            const direct = rawQuery.match(/^(volume|brightness)\s+(\d{1,3})\s*%?$/i);
            if (direct && Number(direct[2]) <= 100) {
                const volumeRequest = direct[1].toLowerCase() === "volume";
                const available = volumeRequest ? audioAvailable : brightnessAvailable;
                return [available ? {
                        kind: "commandArgument",
                        commandId: volumeRequest ? "audio.setVolume" : "brightness.set",
                        argument: direct[2],
                        name: "Set " + direct[1] + " to " + direct[2] + "%",
                        genericName: "Set value",
                        icon: "preferences-system",
                        key: palette.runtime.shellHint("CommandPalette.confirm") + " SET"
                    } : {
                        kind: "unavailable",
                        name: volumeRequest ? "Audio Output Unavailable" : "Hardware Brightness Unavailable",
                        genericName: volumeRequest ? "No controllable PipeWire output" : "No supported hardware backlight",
                        icon: "dialog-warning",
                        key: "UNAVAILABLE"
                    }];
            }
        }

        const conversion = searchScope === "unified" ? PaletteUtilities.convert(rawQuery) : null;
        if (conversion)
            return [
                {
                    kind: "calculation",
                    name: "= " + conversion.result,
                    genericName: conversion.description + " · " + palette.runtime.shellHint("CommandPalette.confirm") + " to copy",
                    icon: "accessories-calculator",
                    key: "COPY",
                    result: conversion.result
                }
            ];

        const explicitCalculation = query.match(/^calc\s+(.+)$/);
        const expression = explicitCalculation ? explicitCalculation[1] : query;
        // Arithmetic works directly in search; other queries retain fuzzy app/action matching.
        const arithmeticQuery = /^[\d\s().+\-*/^]+$/.test(expression) && /\d/.test(expression) && /[+\-*/^]/.test(expression);
        if (searchScope === "unified" && (explicitCalculation || arithmeticQuery)) {
            const result = Calculator.calculate(expression);
            if (result !== null)
                return [
                    {
                        kind: "calculation",
                        name: "= " + result,
                        genericName: expression + " · " + palette.runtime.shellHint("CommandPalette.confirm") + " to copy",
                        icon: "accessories-calculator",
                        key: "COPY",
                        result: result
                    }
                ];
            if (explicitCalculation)
                return [];
        }

        const commandItems = indexedCommands;
        const applicationItems = indexedApplications;

        const items = searchScope === "apps" ? applicationItems : searchScope === "actions" ? commandItems.concat(indexedQuicklinks, indexedSnippets) : commandItems.concat(applicationItems, indexedQuicklinks, indexedSnippets, indexedWindows, indexedWorkspaces);
        // Prefer personalised and active destinations without hiding any
        // commands, applications, quicklinks or workspaces. The ListView
        // virtualises the complete list and remains scrollable with no query.
        if (query.length === 0) {
            if (searchScope !== "unified")
                return items;
            const kindRank = {
                window: 0,
                command: 1,
                quicklink: 2,
                application: 3,
                snippet: 4,
                workspace: 5
            };
            function priority(entry) {
                if (isFavourite(entry))
                    return 0;
                const recent = recentKeys.indexOf(identity(entry));
                return recent >= 0 ? 1 + recent : 100 + (kindRank[entry.kind] ?? 6);
            }
            return items.sort((a, b) => priority(a) - priority(b) || a.name.localeCompare(b.name));
        }

        const matches = items.map(item => ({
                    entry: item,
                    relevance: (item.kind === "quicklink" && (query === item.alias || query.startsWith(item.alias + " ")) ? 0 : score(item, query)) - (isFavourite(item) ? 6 : 0) - (recentKeys.includes(identity(item)) ? 3 : 0)
                })).filter(result => result.relevance < 10000).sort((a, b) => {
            const rank = a.relevance - b.relevance;
            if (rank !== 0)
                return rank;
            if (a.entry.kind !== b.entry.kind)
                return a.entry.kind === "command" ? -1 : 1;
            return a.entry.name.localeCompare(b.entry.name);
        }).map(result => result.entry.kind === "quicklink" ? PaletteUtilities.quicklinkResult(result.entry, rawQuery) : result.entry);
        if (searchScope === "unified")
            matches.push(...localResults.filter(entry => entry && (entry.kind === "file" || entry.kind === "bookmark") && typeof entry.name === "string").map(entry => Object.assign({
                    key: "",
                    keywords: []
                }, entry)));

        if (searchScope !== "unified" || query.length < 2)
            return matches;
        // Emoji names are directly discoverable from unified searches while
        // clipboard history remains private to its dedicated panel.
        return matches.concat(matchingSymbols(query));
    }

    function setLauncherSubmap(enabled: bool): void {
        Hyprland.dispatch(Hyprland.usingLua ? 'hl.dsp.submap("' + (enabled ? "launcher" : "reset") + '")' : "submap " + (enabled ? "launcher" : "reset"));
    }

    function invalidateInteraction(): void {
        interactionGeneration++;
        pendingClipboardLink = null;
    }

    function completePrompt(id: int, value: string, cancelled: bool): void {
        if (!externalPrompt || externalPrompt.id !== id)
            return;
        const preferResults = navigationResultsFocus;
        const owner = activeView;
        const interaction = interactionGeneration;
        externalPrompt = null;
        if (owner)
            owner.respondToPrompt(id, value, cancelled);
        queueFocusReturn(preferResults, owner, interaction);
    }

    function cancelPrompt(): void {
        if (externalPrompt)
            completePrompt(externalPrompt.id, "", true);
    }

    function show(resume = false): void {
        if (promptActive)
            return;
        invalidateInteraction();
        closeTimer.stop();
        // Preserve visibility when reopening during the exit animation.
        open = true;
        closing = false;
        suspended = false;
        setLauncherSubmap(true);
        if (!resume) {
            copyFeedback = "";
            actionMode = false;
            parameterTarget = null;
        }
        queueFileSearch(!resume);
        queueSymbolSearch(!resume);
        if (!resume && resultModel.values.length === 0) {
            results.currentIndex = -1;
            results.positionViewAtBeginning();
        } else if (!resume && (results.currentIndex < 0 || results.currentIndex >= resultModel.values.length)) {
            results.currentIndex = 0;
        }
        if (resume && nested && activeView && activeView.resume)
            activeView.resume();
        search.forceActiveFocus();
        if (resume)
            Qt.callLater(() => {
                if (!palette.open)
                    return;
                results.currentIndex = Math.max(-1, Math.min(palette.suspendedResultIndex, displayedModel.values.length - 1));
                results.contentY = Math.max(0, Math.min(palette.suspendedScrollY, results.contentHeight - results.height));
                if (palette.suspendedResultsFocus && results.visible)
                    results.forceActiveFocus();
                else if (!palette.activeView || !palette.activeView.detailsOpen)
                    search.forceActiveFocus();
            });
    }

    function hide(suspend = false): void {
        if (!open)
            return;
        cancelPrompt();
        invalidateInteraction();
        if (suspend) {
            suspendedResultsFocus = results.activeFocus;
            suspendedScrollY = results.contentY;
            suspendedResultIndex = results.currentIndex;
            if (nested && activeView && activeView.suspend)
                activeView.suspend();
        }
        suspended = suspend;

        // Keep the Wayland surface mapped until its exit animation completes.
        closing = motion.enabled;
        open = false;
        if (!suspend) {
            helpOpen = false;
            actionMode = false;
            parameterTarget = null;
        }
        fileSocketReconnect.stop();
        fileSearchDebounce.stop();
        symbolSearchDebounce.stop();
        if (!suspend)
            symbolResults = [];
        indexSocket.connected = false;
        setLauncherSubmap(false);
        if (closing)
            closeTimer.restart();
        else if (!suspend && nested)
            leaveView();
    }

    function toggle(): void {
        if (promptActive)
            return;
        if (open)
            hide(true);
        else
            show(suspended);
    }

    function identity(entry: var): string {
        if (!entry)
            return "";
        if (nested)
            return activeViewId + ":" + (entry.id || entry.name);
        return entry.kind + ":" + (entry.commandId || entry.alias || entry.address || entry.workspaceId || (entry.desktopEntry && entry.desktopEntry.id) || entry.path || entry.url || entry.result || entry.name);
    }

    function selectedEntry(): var {
        return !actionMode && results.currentIndex >= 0 && results.currentIndex < resultModel.values.length ? resultModel.values[results.currentIndex] : null;
    }

    function optionsFor(entry: var): var {
        if (nested)
            return activeView ? activeView.actionsFor(entry) : [];
        if (!entry || entry.kind === "unavailable" || entry.kind === "paletteInfo")
            return [];
        let options = [
            {
                kind: "paletteAction",
                action: "primary",
                name: entry.kind === "calculation" || entry.kind === "symbol" ? "Copy Result" : "Open / Run",
                genericName: entry.name,
                icon: "system-run",
                key: palette.runtime.shellHint("CommandPalette.confirm") + " RUN"
            }
        ];
        if (entry.kind === "window")
            options[0].name = "Focus Window";
        if (entry.kind === "workspace")
            options[0].name = "Switch Workspace";
        if (entry.kind === "application") {
            const desktopId = String((entry.desktopEntry || {}).id || "").toLowerCase().replace(/\.desktop$/, "");
            const appName = entry.name.toLowerCase();
            const candidates = [desktopId, desktopId.split(".").pop(), appName].filter(Boolean);
            const current = indexedWindows.find(win => {
                if (!win.toplevel || !win.toplevel.lastIpcObject)
                    return false;
                const klass = String(win.toplevel.lastIpcObject.class || "").toLowerCase();
                return candidates.some(name => klass === name || klass.endsWith("." + name));
            });
            if (current)
                options.push({
                    kind: "paletteAction",
                    action: "focus",
                    name: "Switch to Existing Window",
                    genericName: current.name,
                    icon: "window",
                    key: "",
                    window: current.toplevel
                });
            options.push({
                kind: "paletteAction",
                action: "copyName",
                name: "Copy Application Name",
                genericName: entry.name,
                icon: "edit-copy",
                key: ""
            });
        }
        if (entry.kind === "quicklink" && entry.url)
            options.push({
                kind: "paletteAction",
                action: "copyUrl",
                name: "Copy Search URL",
                genericName: entry.url,
                icon: "edit-copy",
                key: ""
            });
        if (entry.kind === "quicklink" && entry.needsQuery)
            options.push({
                kind: "paletteAction",
                action: "search",
                name: "Enter Website Search",
                genericName: entry.alias + " <query>",
                icon: "edit-find",
                key: ""
            });
        if (entry.kind === "file") {
            options.push({
                kind: "paletteAction",
                action: "openWith",
                name: "Open With…",
                genericName: "Choose a desktop application",
                icon: "application-x-executable",
                key: ""
            });
            options.push({
                kind: "paletteAction",
                action: "preview",
                name: "Preview File Details",
                genericName: "Inspect metadata and supported small text files",
                icon: "document-properties",
                key: ""
            });
            options.push({
                kind: "paletteAction",
                action: "reveal",
                name: "Open Containing Folder",
                genericName: entry.path,
                icon: "folder-open",
                key: ""
            });
            options.push({
                kind: "paletteAction",
                action: "terminalFolder",
                name: "Open Containing Folder in Terminal",
                genericName: entry.path,
                icon: "utilities-terminal",
                key: ""
            });
            options.push({
                kind: "paletteAction",
                action: "copyPath",
                name: "Copy Path",
                genericName: entry.path,
                icon: "edit-copy",
                key: ""
            });
        }
        if (entry.kind === "bookmark" && entry.url)
            options.push({
                kind: "paletteAction",
                action: "copyUrl",
                name: "Copy Bookmark URL",
                genericName: entry.url,
                icon: "edit-copy",
                key: ""
            });
        if (entry.kind === "window") {
            options.push({
                kind: "paletteAction",
                action: "move",
                name: "Move Window to Workspace…",
                genericName: entry.genericName,
                icon: "view-grid",
                key: ""
            });
            options.push({
                kind: "paletteAction",
                action: "float",
                name: "Toggle Floating",
                genericName: "Change this window's layout",
                icon: "window",
                key: ""
            });
        }
        if (entry.kind === "workspace")
            options.push({
                kind: "paletteAction",
                action: "moveFocused",
                name: "Move Focused Window Here",
                genericName: entry.name,
                icon: "view-grid",
                key: ""
            });
        if (["command", "application", "quicklink"].includes(entry.kind))
            options.push({
                kind: "paletteAction",
                action: "favourite",
                name: isFavourite(entry) ? "Remove from Favourites" : "Add to Favourites",
                genericName: entry.name,
                icon: "starred",
                key: ""
            });
        if (entry.kind === "command")
            options.push({
                kind: "paletteAction",
                action: "copyName",
                name: "Copy Command Name",
                genericName: entry.name,
                icon: "edit-copy",
                key: ""
            });
        if (entry.kind === "calculation" || entry.kind === "symbol" || entry.kind === "snippet") {
            options[0].name = "Copy to Clipboard";
            options[0].key = palette.runtime.shellHint("CommandPalette.confirm") + " COPY";
        }
        return options;
    }

    function openActions(): void {
        const entry = selectedEntry();
        if (!entry || actionMode)
            return;
        const options = optionsFor(entry);
        if (options.length === 0) {
            copyFeedback = "NO AVAILABLE ACTIONS";
            return;
        }
        pendingPreviewRequestId = 0;
        priorQuery = search.text;
        actionTarget = entry;
        actionEntries = options;
        actionMode = true;
        actionQuery = "";
        search.text = "";
        results.currentIndex = 0;
        search.forceActiveFocus();
    }

    function copyText(value: string, keepOpen: bool): void {
        if (calculationCopy.running) {
            copyFeedback = "COPY IN PROGRESS";
            return;
        }
        copyFeedback = "COPYING";
        copyOnSuccessClose = !keepOpen;
        calculationGeneration = interactionGeneration;
        pendingCopyText = value;
        calculationCopy.stdinEnabled = true;
        calculationCopy.exec([runtime.copyText, "--type", "text/plain;charset=utf-8"]);
    }

    function beginParameter(entry: var, mode: string): void {
        invalidateInteraction();
        priorQuery = search.text;
        parameterTarget = Object.assign({}, entry, {
            parameterMode: mode
        });
        actionMode = false;
        actionTarget = null;
        search.text = "";
        selectionIdentity = "";
        results.currentIndex = -1;
        search.forceActiveFocus();
    }

    function openQuicklinkUrl(link: var, url: string, keepOpen: bool): void {
        if (link.browser) {
            if (quicklinkBrowserProcess.running || browserPending) {
                copyFeedback = "BROWSER IN PROGRESS";
                return;
            }
            pendingQuicklinkKeepOpen = keepOpen;
            browserGeneration = interactionGeneration;
            browserPending = true;
            copyFeedback = "OPENING";
            quicklinkBrowserProcess.exec([runtime.paletteSearch, "launch-url", link.browser, url]);
            return;
        }
        if (!keepOpen)
            hide();
        copyFeedback = "LAUNCH REQUEST SENT";
        Quickshell.execDetached([runtime.urlOpen, url]);
    }

    function runEntry(entry: var, keepOpen: bool): void {
        if (!entry)
            return;
        if (nested) {
            if (activeView)
                activeView.activated(entry, keepOpen);
            return;
        }
        if (entry.kind === "unavailable") {
            copyFeedback = "CONTROL UNAVAILABLE";
            return;
        }
        if (entry.kind === "calculation" || entry.kind === "symbol" || entry.kind === "snippet") {
            copyText(entry.kind === "snippet" ? entry.snippetText : entry.result, keepOpen);
            return;
        }
        if (entry.kind === "quicklink" && entry.needsQuery && !entry.parameter) {
            beginParameter(entry, "search");
            return;
        }
        if (entry.kind === "quicklink" && entry.needsClipboard) {
            beginParameter(entry, "confirmClipboard");
            return;
        }
        if (entry.kind === "command" && entry.commandId === "notifications.clear") {
            beginParameter(entry, "confirm");
            return;
        }
        if (entry.kind === "command" && entry.parameterMode) {
            beginParameter(entry, entry.parameterMode);
            return;
        }
        if (entry.kind === "commandArgument") {
            if (!keepOpen)
                hide();
            argumentCommandTriggered(entry.commandId, entry.argument);
            return;
        }
        if (entry.kind === "quicklink" && entry.url) {
            rememberEntry(entry);
            openQuicklinkUrl(entry, entry.url, keepOpen);
            return;
        }
        const destination = entry.kind === "command" ? (viewRegistrations || []).find(view => view.commandId === entry.commandId || (view.commands || []).some(command => command.id === entry.commandId)) : null;
        if (destination) {
            rememberEntry(entry);
            const subcommand = (destination.commands || []).find(command => command.id === entry.commandId);
            enterView(destination.id, false, subcommand ? subcommand.viewAction || "" : "");
            return;
        }
        if (!keepOpen)
            hide();
        rememberEntry(entry);
        if (entry.kind === "command" && entry.commandId === "launcher.clearRecent")
            usageHistory.recent = "[]";
        else if (entry.kind === "command" && entry.commandId === "launcher.toggleHistory") {
            launcherPreferences.rememberRecent = !launcherPreferences.rememberRecent;
            if (!launcherPreferences.rememberRecent)
                usageHistory.recent = "[]";
        } else if (entry.kind === "command")
            commandTriggered(entry.commandId);
        else if (entry.kind === "application" && entry.desktopEntry)
            entry.desktopEntry.execute();
        else if (entry.kind === "file" && entry.path)
            Quickshell.execDetached([runtime.urlOpen, entry.path]);
        else if (entry.kind === "bookmark" && entry.url)
            Quickshell.execDetached([runtime.urlOpen, entry.url]);
        else if (entry.kind === "window" && entry.toplevel && entry.toplevel.wayland)
            entry.toplevel.wayland.activate();
        else if (entry.kind === "workspace" && entry.workspaceId > 0 && entry.workspaceId <= 10)
            Hyprland.dispatch('hl.dsp.focus({ workspace = "' + entry.workspaceId + '" })');
        if (keepOpen)
            search.forceActiveFocus();
    }

    function executeAction(option: var, keepOpen: bool): void {
        const target = actionTarget;
        if (!target || !option)
            return;
        leaveActions();
        if (nested) {
            if (activeView)
                activeView.actionExecuted(target, option.action, keepOpen);
            return;
        }
        if (option.action === "primary") {
            runEntry(target, keepOpen);
            return;
        }
        if (option.action === "search") {
            beginParameter(target, "search");
            return;
        }
        if (option.action === "favourite") {
            toggleFavourite(target);
            search.forceActiveFocus();
            return;
        }
        if (option.action === "preview") {
            requestFilePreview(target);
            return;
        }
        if (option.action === "back") {
            actionTarget = target;
            actionEntries = optionsFor(target);
            actionMode = true;
            actionQuery = "";
            search.text = "";
            results.currentIndex = 0;
            return;
        }
        if (option.action === "copyName" || option.action === "copyUrl" || option.action === "copyPath") {
            copyText(option.action === "copyUrl" ? target.url : option.action === "copyPath" ? target.path : target.name, keepOpen);
            return;
        }
        if (option.action === "move") {
            beginParameter(target, "move");
            return;
        }
        if (option.action === "openWith") {
            beginParameter(target, "openWith");
            return;
        }
        if (option.action === "reveal") {
            if (!keepOpen)
                hide();
            Quickshell.execDetached([runtime.urlOpen, target.path.substring(0, target.path.lastIndexOf("/")) || "/"]);
            return;
        }
        if (option.action === "terminalFolder") {
            if (!keepOpen)
                hide();
            Quickshell.execDetached([runtime.terminal, "--directory", target.path.substring(0, target.path.lastIndexOf("/")) || "/"]);
            return;
        }
        if (!keepOpen)
            hide();
        if (option.action === "float" && target.kind === "window" && /^0x[0-9a-f]+$/i.test(target.address)) {
            Hyprland.dispatch('hl.dsp.window.float({ action = "toggle", window = "address:' + target.address + '" })');
            return;
        }
        if (option.action === "focus" && option.window && option.window.wayland)
            option.window.wayland.activate();
        else if (option.action === "moveFocused" && target.workspaceId > 0 && target.workspaceId <= 10)
            Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + target.workspaceId + '", follow = false })');
        if (keepOpen)
            search.forceActiveFocus();
    }

    function launchIndex(index: int): void {
        if (!open || promptActive || parameterTarget || index < 0 || index >= displayedModel.values.length)
            return;
        const entry = displayedModel.values[index];
        if (!entry || ["paletteInfo", "unavailable"].includes(entry.kind))
            return;
        results.currentIndex = index;
        launchCurrent(false);
    }

    function launchCurrent(keepOpen: bool): void {
        if (parameterTarget && parameterTarget.parameterMode === "openWith") {
            if (pendingFileOpenWith || results.currentIndex < 0 || results.currentIndex >= resultModel.values.length)
                return;
            const selected = resultModel.values[results.currentIndex];
            const desktopId = selected && selected.desktopEntry ? selected.desktopEntry.id : "";
            if (!desktopId || !runtime.paletteSearch)
                return;
            pendingFileOpenWith = true;
            fileOpenWithGeneration = interactionGeneration;
            copyFeedback = "OPENING";
            fileOpenWithProcess.exec([runtime.paletteSearch, "launch", desktopId, parameterTarget.path]);
            return;
        }
        if (parameterTarget && parameterTarget.parameterMode === "confirmClipboard") {
            if (quicklinkClipboardRead.running || clipboardPending)
                return;
            pendingClipboardLink = parameterTarget;
            pendingQuicklinkKeepOpen = keepOpen;
            clipboardGeneration = interactionGeneration;
            clipboardPending = true;
            copyFeedback = "READING CLIPBOARD";
            quicklinkClipboardRead.exec([runtime.clipboardPaste, "--no-newline", "--type", "text/plain"]);
            return;
        }
        if (parameterTarget && parameterTarget.parameterMode === "confirm") {
            const commandId = parameterTarget.commandId;
            if (!keepOpen)
                hide();
            commandTriggered(commandId);
            return;
        }
        if (parameterTarget && parameterTarget.parameterMode === "percent") {
            const value = Number(search.text.trim());
            if (!/^\d{1,3}$/.test(search.text.trim()) || !Number.isInteger(value) || value < 0 || value > 100) {
                copyFeedback = "ENTER A PERCENTAGE 0–100";
                return;
            }
            const commandId = parameterTarget.commandId;
            if (!keepOpen)
                hide();
            argumentCommandTriggered(commandId, String(value));
            return;
        }
        if (parameterTarget && parameterTarget.parameterMode === "move") {
            const workspaceId = Number(search.text.trim());
            if (!Number.isInteger(workspaceId) || workspaceId < 1 || workspaceId > 10) {
                copyFeedback = "ENTER WORKSPACE 1–10";
                return;
            }
            const addr = parameterTarget.address;
            if (!/^0x[0-9a-f]+$/i.test(addr))
                return;
            if (!keepOpen)
                hide();
            Hyprland.dispatch('hl.dsp.window.move({ workspace = "' + workspaceId + '", follow = false, window = "address:' + addr + '" })');
            return;
        }
        if (results.currentIndex < 0 || results.currentIndex >= displayedModel.values.length) {
            if (nested && activeView && !actionMode)
                activeView.activateMissing();
            return;
        }
        const entry = displayedModel.values[results.currentIndex];
        if (entry.kind === "paletteInfo")
            return;
        if (actionMode) {
            executeAction(entry, keepOpen);
            return;
        }
        runEntry(entry, keepOpen);
    }

    Rectangle {
        anchors.fill: parent
        color: theme.scrimStrong
        opacity: 0 // The compositor handles background dimming.

        Behavior on opacity {
            NumberAnimation {
                duration: motion.fast
                easing.type: palette.open ? motion.enterType : motion.exitType
                easing.bezierCurve: palette.open ? motion.enterCurve : motion.exitCurve
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: palette.hide()
        }
    }

    ShellSurface {
        id: card

        width: Math.min(palette.width - 80, palette.nested && palette.activeView && palette.activeView.detailsOpen ? 1000 : palette.nested && palette.activeView && palette.activeView.previewVisible ? 1100 : 780)
        Behavior on width {
            Anim {
                motion: palette.motion
                type: Anim.FastSpatial
            }
        }
        // The opening palette fits actual suggestions; typed searches grow
        // the same surface rather than leaving a mostly empty fixed panel.
        height: palette.promptActive ? Math.min(palette.height - 120, Math.max(theme.fontSize(350), paletteIntro.implicitHeight + theme.spacing5 * 2 + (palette.externalPrompt.kind === "choice" ? palette.externalPrompt.choices.length * (theme.minActionTarget + theme.spacing2) + 130 : 190))) : Math.min(palette.height - 120, theme.fontSize(palette.nested && palette.activeView ? palette.activeView.maximumHeight : 675), Math.max(theme.fontSize(palette.nested && palette.activeView && palette.activeView.detailsOpen ? palette.activeView.detailsMinimumHeight : palette.nested && palette.activeView ? palette.activeView.minimumHeight : 230), paletteIntro.implicitHeight + searchBox.height + footer.implicitHeight + theme.spacing5 * 2 + theme.spacing3 * 3 + (nestedToolbar.visible ? nestedToolbar.height + theme.spacing2 : 0) + (palette.nested && palette.activeView && palette.activeView.detailsOpen ? 0 : Math.min(displayedModel.values.length, 9) * (theme.fontSize(57) + theme.spacing1))))
        Behavior on height {
            enabled: palette.open && palette.motion.enabled
            Anim {
                motion: palette.motion
                type: Anim.FastSpatial
            }
        }
        anchors {
            horizontalCenter: parent.horizontalCenter
            top: parent.top
            topMargin: Math.max(86, palette.height * 0.13)
        }

        theme: palette.theme
        motion: palette.motion
        surfaceLayer: ShellSurface.Pane
        cornerRadius: theme.radiusPanel

        scale: palette.open ? 1 : theme.panelClosedScale
        opacity: palette.open ? 1 : 0

        Behavior on scale {
            NumberAnimation {
                duration: motion.normal
                easing.type: palette.open ? motion.enterType : motion.exitType
                easing.bezierCurve: palette.open ? motion.enterCurve : motion.exitCurve
            }
        }

        Behavior on opacity {
            NumberAnimation {
                duration: motion.fast
                easing.type: motion.effectsType
                easing.bezierCurve: motion.effectsCurve
            }
        }

        Item {
            anchors.fill: parent
            anchors.margins: theme.spacing5

            Column {
                id: paletteIntro
                anchors {
                    left: parent.left
                    right: parent.right
                    top: parent.top
                }
                spacing: theme.spacing1

                Text {
                    text: palette.actionMode ? "COMMAND PALETTE · ACTIONS" : palette.nested ? "COMMAND PALETTE · " + palette.activeViewId.toUpperCase() : palette.parameterTarget ? "COMMAND PALETTE · ARGUMENT" : "COMMAND PALETTE · SEARCH / CALCULATE"
                    color: palette.scopeAccent
                    font.family: runtime.fontSans
                    font.pixelSize: theme.fontPanelEyebrow
                    font.weight: Font.DemiBold
                    font.letterSpacing: 0.7
                }
                Row {
                    width: parent.width
                    spacing: theme.spacing2

                    Text {
                        width: Math.max(1, parent.width - helpButton.width - (detailBack.visible ? detailBack.width + parent.spacing : 0) - parent.spacing)
                        anchors.verticalCenter: parent.verticalCenter
                        text: palette.actionMode ? "Actions for " + palette.actionTarget.name : palette.nested && palette.activeView ? palette.activeView.title : palette.parameterTarget ? (palette.parameterTarget.parameterMode === "move" ? "Move to workspace" : palette.parameterTarget.name) : "What do you want to do?"
                        elide: Text.ElideRight
                        color: theme.textStrong
                        font.family: runtime.fontSans
                        font.pixelSize: theme.fontSize(24)
                        font.weight: Font.DemiBold
                    }

                    ShellAction {
                        id: detailBack
                        visible: !palette.promptActive && palette.nested && !!palette.activeView && palette.activeView.detailsOpen
                        width: visible ? Math.max(88, implicitWidth) : 0
                        height: 40
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: palette.runtime
                        theme: palette.theme
                        motion: palette.motion
                        compact: true
                        horizontalCompact: true
                        title: detailKeyboardOwner.focusedDescendant ? "Exit control" : "Back"
                        icon: "󰁍"
                        actionId: "CommandPalette.back"
                        onActivated: palette.dismissOrReset()
                    }

                    ShellSurface {
                        id: helpButton
                        visible: !palette.promptActive
                        width: 36
                        height: 36
                        anchors.verticalCenter: parent.verticalCenter
                        theme: palette.theme
                        motion: palette.motion
                        surfaceLayer: ShellSurface.Control
                        cornerRadius: theme.radiusLarge
                        selected: palette.helpOpen
                        fillColor: palette.helpOpen ? theme.selectedTabFill : theme.expressiveSurface
                        Accessible.role: Accessible.Button
                        Accessible.name: "Keyboard help"
                        Accessible.onPressAction: palette.helpOpen = true
                        KeyHint {
                            anchors.centerIn: parent
                            runtime: palette.runtime
                            theme: palette.theme
                            shortcut: palette.runtime.shellHint("CommandPalette.help")
                            compact: true
                            emphasized: palette.helpOpen
                        }
                        StateLayer {
                            anchors.fill: parent
                            theme: palette.theme
                            motion: palette.motion
                            cornerRadius: theme.radiusLarge
                            selected: palette.helpOpen
                            onActivated: palette.helpOpen = true
                        }
                    }
                }

                Row {
                    width: parent.width
                    spacing: theme.spacing2
                    visible: !palette.nested

                    Repeater {
                        model: [
                            {
                                title: "Unified",
                                scope: "unified",
                                shortcut: palette.runtime.shellHint("CommandPalette.unified")
                            },
                            {
                                title: "Apps",
                                scope: "apps",
                                shortcut: palette.runtime.shellHint("CommandPalette.apps")
                            },
                            {
                                title: "Actions",
                                scope: "actions",
                                shortcut: palette.runtime.shellHint("CommandPalette.actions")
                            },
                            {
                                title: "Emoji",
                                scope: "emoji",
                                shortcut: palette.runtime.shellHint("CommandPalette.emoji")
                            }
                        ]
                        delegate: ShellAction {
                            required property var modelData
                            width: (paletteIntro.width - palette.theme.spacing2 * 3) / 4
                            height: 38
                            runtime: palette.runtime
                            theme: palette.theme
                            motion: palette.motion
                            compact: true
                            horizontalCompact: true
                            title: modelData.title
                            shortcut: modelData.shortcut
                            activeColor: palette.theme.choiceColor
                            active: palette.searchScope === modelData.scope
                            onActivated: palette.chooseScope(modelData.scope)
                        }
                    }
                }
            }

            PalettePrompt {
                id: credentialPrompt
                anchors {
                    top: paletteIntro.bottom
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    topMargin: theme.spacing3
                }
                visible: palette.promptActive
                request: palette.externalPrompt
                runtime: palette.runtime
                theme: palette.theme
                motion: palette.motion
                onSubmitted: (id, value) => palette.completePrompt(id, value, false)
                onCancelled: id => palette.completePrompt(id, "", true)
            }

            SearchFieldSurface {
                id: searchBox
                visible: !palette.promptActive && !(palette.nested && palette.activeView && palette.activeView.detailsOpen && palette.activeView.hideSearchInDetails)
                enabled: visible

                theme: palette.theme
                motion: palette.motion
                fieldFocused: search.activeFocus
                height: visible ? 60 : 0
                anchors {
                    top: paletteIntro.bottom
                    topMargin: theme.spacing3
                    left: parent.left
                    right: parent.right
                }

                Behavior on borderColor {
                    ColorAnimation {
                        duration: motion.fast
                        easing.type: motion.effectsType
                        easing.bezierCurve: motion.effectsCurve
                    }
                }

                Text {
                    id: prompt

                    anchors {
                        left: parent.left
                        leftMargin: theme.spacing4
                        verticalCenter: parent.verticalCenter
                    }

                    text: ">"
                    color: theme.readableColor(theme.searchColor, theme.controlBase)
                    font.family: runtime.fontMono
                    font.pixelSize: theme.fontSize(20)
                    font.weight: Font.Bold
                }

                TextInput {
                    id: search

                    anchors {
                        left: prompt.right
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: theme.spacing3
                        rightMargin: theme.spacing3
                    }

                    color: theme.textStrong
                    selectionColor: palette.theme.selectionFill
                    selectedTextColor: theme.textStrong
                    font.family: runtime.fontSans
                    font.pixelSize: theme.fontSize(18)
                    clip: true

                    Text {
                        anchors.fill: parent
                        visible: search.text.length === 0
                        text: palette.actionMode ? "Search available actions…" : palette.nested && palette.activeView ? palette.activeView.placeholder : palette.parameterTarget ? (palette.parameterTarget.parameterMode === "openWith" ? "Find an application…" : palette.parameterTarget.parameterMode === "confirmClipboard" ? "Press " + palette.runtime.shellHint("CommandPalette.confirm") + " to confirm clipboard sharing" : palette.parameterTarget.parameterMode === "confirm" ? "Press " + palette.runtime.shellHint("CommandPalette.confirm") + " again to confirm" : palette.parameterTarget.parameterMode === "move" ? "Workspace number (1–10)…" : palette.parameterTarget.parameterMode === "percent" ? "Percentage (0–100)…" : "Website search terms…") : palette.searchScope === "emoji" ? "Search emoji, Unicode names or U+2192…" : palette.searchScope === "apps" ? "Search applications…" : palette.searchScope === "actions" ? "Search desktop actions…" : "Apps, commands, windows, Quicklinks, 15 km to miles…"
                        color: theme.textMuted
                        font: search.font
                        verticalAlignment: Text.AlignVCenter
                    }

                    onActiveFocusChanged: {
                        if (activeFocus && palette.open && !palette.promptActive && !palette.actionMode && !(palette.activeView && palette.activeView.detailsOpen))
                            palette.navigationResultsFocus = false;
                    }

                    onTextChanged: {
                        palette.copyFeedback = "";
                        if (palette.actionMode) {
                            palette.actionQuery = text;
                            results.currentIndex = contextActions.matches.length > 0 ? 0 : -1;
                        } else {
                            if (palette.nested && palette.activeView)
                                palette.activeView.query = text;
                            palette.selectionIdentity = "";
                            palette.queueFileSearch();
                            palette.queueSymbolSearch();
                            results.currentIndex = displayedModel.values.length > 0 ? 0 : -1;
                        }
                    }

                    Keys.onPressed: event => {
                        if (palette.helpOpen) {
                            palette.handleHelpKey(event.key, event.modifiers, event.isAutoRepeat);
                            event.accepted = true;
                            return;
                        }
                        if (event.isAutoRepeat && (event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter"))) {
                            event.accepted = true;
                            return;
                        }
                        if ((event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter")) && (palette.runtime.shellModifier("palette", "Alt", event.modifiers))) {
                            palette.toggleActions();
                            event.accepted = true;
                        } else if (event.key === palette.runtime.shellKeyCode("palette", "Tab")) {
                            if (displayedModel.values.length > 0 || nestedToolbar.visible)
                                results.forceActiveFocus();
                            event.accepted = true;
                        } else if (event.key === palette.runtime.shellKeyCode("palette", "Escape")) {
                            if (!event.isAutoRepeat)
                                palette.dismissOrReset();
                            event.accepted = true;
                        } else if (palette.runtime.shellNavigates("palette", "down", event.key, "arrows", event.modifiers)) {
                            results.currentIndex = Math.min(displayedModel.values.length - 1, results.currentIndex + 1);
                            event.accepted = true;
                        } else if (palette.runtime.shellNavigates("palette", "up", event.key, "arrows", event.modifiers)) {
                            results.currentIndex = Math.max(0, results.currentIndex - 1);
                            event.accepted = true;
                        } else if (event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter")) {
                            palette.launchCurrent(palette.runtime.shellModifier("palette", "Shift", event.modifiers));
                            event.accepted = true;
                        }
                    }
                }
            }

            Row {
                id: nestedToolbar
                visible: !palette.promptActive && palette.nested && !!palette.activeView && palette.activeView.toolbarActions.length > 0 && !palette.actionMode && !palette.activeView.detailsOpen
                spacing: theme.spacing2
                anchors {
                    top: searchBox.bottom
                    left: parent.left
                    right: parent.right
                    topMargin: theme.spacing2
                }
                height: visible ? palette.activeView.toolbarHeight : 0

                Repeater {
                    model: nestedToolbar.visible && palette.activeView ? palette.activeView.toolbarActions : []
                    delegate: ShellAction {
                        required property var modelData
                        readonly property int actionCount: palette.activeView ? palette.activeView.toolbarActions.length : 0
                        width: Math.max(1, (nestedToolbar.width - Math.max(0, actionCount - 1) * nestedToolbar.spacing) / Math.max(1, actionCount))
                        height: nestedToolbar.height
                        runtime: palette.runtime
                        theme: palette.theme
                        motion: palette.motion
                        compact: true
                        horizontalCompact: true
                        title: modelData.title
                        icon: modelData.icon || ""
                        actionId: modelData.actionId || ""
                        active: !!modelData.active
                        onActivated: {
                            if (palette.activeView)
                                palette.activeView.toolbarAction(modelData.action);
                        }
                    }
                }
            }

            ListView {
                id: results
                visible: !palette.promptActive && !(palette.activeView && palette.activeView.detailsOpen)
                enabled: visible

                anchors {
                    top: nestedToolbar.visible ? nestedToolbar.bottom : searchBox.bottom
                    right: nestedPreview.visible ? nestedPreview.left : parent.right
                    bottom: footer.top
                    left: parent.left
                    rightMargin: nestedPreview.visible ? theme.spacing3 : 0
                    topMargin: theme.spacing3
                    bottomMargin: theme.spacing3
                }

                model: displayedModel
                spacing: theme.spacing1
                clip: true
                currentIndex: -1
                onActiveFocusChanged: {
                    if (activeFocus && palette.open && !palette.promptActive && !palette.actionMode && !(palette.activeView && palette.activeView.detailsOpen))
                        palette.navigationResultsFocus = true;
                }
                onCurrentIndexChanged: {
                    if (!palette.actionMode && currentIndex >= 0 && currentIndex < resultModel.values.length)
                        palette.selectionIdentity = palette.identity(resultModel.values[currentIndex]);
                    if (palette.nested && palette.activeView && !palette.actionMode)
                        palette.activeView.selectedEntry = currentIndex >= 0 && currentIndex < resultModel.values.length ? resultModel.values[currentIndex] : null;
                }
                // The model update and keyboard handlers own the selection;
                // rebinding it to model length would override J/K navigation.
                // Autorepeated navigation must be immediate; the focused
                // surface itself still animates its tonal state.
                highlightMoveDuration: 0
                highlightResizeDuration: 0

                Keys.priority: Keys.BeforeItem
                Keys.onPressed: event => {
                    if (palette.helpOpen) {
                        palette.handleHelpKey(event.key, event.modifiers, event.isAutoRepeat);
                        event.accepted = true;
                        return;
                    }
                    if (event.isAutoRepeat && (event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter"))) {
                        event.accepted = true;
                        return;
                    }
                    if ((event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter")) && (palette.runtime.shellModifier("palette", "Alt", event.modifiers))) {
                        palette.toggleActions();
                    } else if (!event.isAutoRepeat && palette.runtime.shellMatchesHint("CommandPalette.help", event.key, event.modifiers)) {
                        palette.helpOpen = true;
                    } else if (!event.isAutoRepeat && palette.activateToolbarHint(event.key, event.modifiers)) {
                        event.accepted = true;
                        return;
                    } else if (event.key === palette.runtime.shellKeyCode("palette", "Tab") || event.key === palette.runtime.shellKeyCode("palette", "I") || event.key === palette.runtime.shellKeyCode("palette", "Slash")) {
                        search.forceActiveFocus();
                    } else if (event.key === palette.runtime.shellKeyCode("palette", "Escape")) {
                        if (!event.isAutoRepeat)
                            palette.dismissOrReset();
                    } else if (palette.runtime.shellNavigates("palette", "down", event.key, "all", event.modifiers)) {
                        results.currentIndex = Math.min(displayedModel.values.length - 1, results.currentIndex + 1);
                    } else if (palette.runtime.shellNavigates("palette", "up", event.key, "all", event.modifiers)) {
                        results.currentIndex = Math.max(0, results.currentIndex - 1);
                    } else if (event.key === palette.runtime.shellKeyCode("palette", "U") || event.key === palette.runtime.shellKeyCode("palette", "PageUp") || event.key === palette.runtime.shellKeyCode("palette", "D") || event.key === palette.runtime.shellKeyCode("palette", "PageDown")) {
                        const rows = Math.max(1, Math.floor(results.height / (57 + results.spacing) / 2));
                        results.currentIndex = Math.max(0, Math.min(displayedModel.values.length - 1, results.currentIndex + ((event.key === palette.runtime.shellKeyCode("palette", "D") || event.key === palette.runtime.shellKeyCode("palette", "PageDown")) ? rows : -rows)));
                    } else if (event.key === palette.runtime.shellKeyCode("palette", "Return") || event.key === palette.runtime.shellKeyCode("palette", "Enter")) {
                        palette.launchCurrent(palette.runtime.shellModifier("palette", "Shift", event.modifiers));
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                highlight: SquircleSurface {
                    exponent: theme.squircleExponent
                    cornerRadius: theme.radiusMedium
                    fillColor: theme.selectionFill
                    borderColor: theme.focusColor
                    borderWidth: theme.borderThin
                }

                delegate: Item {
                    id: result

                    required property var modelData
                    required property int index

                    width: ListView.view.width
                    height: Math.max(57, moreAction.implicitHeight + theme.spacing2)

                    Row {
                        anchors {
                            fill: parent
                            leftMargin: theme.spacing3
                            rightMargin: theme.spacing3
                        }
                        spacing: theme.spacing3

                        SquircleSurface {
                            width: 36
                            height: 36
                            anchors.verticalCenter: parent.verticalCenter
                            exponent: theme.squircleExponent
                            cornerRadius: theme.radiusSmall
                            fillColor: result.ListView.isCurrentItem ? theme.choiceFill(theme.choiceColor) : theme.controlBase
                            borderColor: result.ListView.isCurrentItem ? theme.focusColor : theme.subtleBorder
                            borderWidth: theme.borderThin
                            Behavior on fillColor {
                                ColorAnimation {
                                    duration: palette.motion.effectsFast
                                    easing.type: palette.motion.effectsType
                                    easing.bezierCurve: palette.motion.effectsCurve
                                }
                            }
                            Behavior on borderColor {
                                ColorAnimation {
                                    duration: palette.motion.effectsFast
                                    easing.type: palette.motion.effectsType
                                    easing.bezierCurve: palette.motion.effectsCurve
                                }
                            }

                            Text {
                                anchors.centerIn: parent
                                text: result.index < 9 && !palette.parameterTarget && result.modelData.kind !== "paletteInfo" && result.modelData.kind !== "unavailable" ? result.index + 1 : ""
                                color: result.ListView.isCurrentItem ? theme.readableColor(theme.choiceColor, theme.selectionFill) : theme.textMuted
                                font.family: runtime.fontMono
                                font.pixelSize: theme.fontSize(11)
                                font.weight: Font.Bold
                            }
                        }

                        Item {
                            width: 36
                            height: parent.height

                            Image {
                                visible: !modelData.glyph
                                anchors.centerIn: parent
                                width: 29
                                height: 29
                                source: modelData.icon ? Quickshell.iconPath(modelData.icon, "application-x-executable") : Quickshell.iconPath("application-x-executable")
                                sourceSize.width: width
                                sourceSize.height: height
                                asynchronous: true
                                fillMode: Image.PreserveAspectFit
                            }
                            Text {
                                anchors.centerIn: parent
                                visible: !!modelData.glyph
                                text: modelData.glyph || ""
                                font.family: modelData.glyphFont || runtime.fontSans
                                color: theme.textStrong
                                font.pixelSize: theme.fontSize(24)
                            }
                        }

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(1, parent.width - 72 - resultTail.width - parent.spacing * 3)
                            spacing: 1

                            MarqueeText {
                                width: parent.width
                                text: modelData.name
                                textFormat: Text.PlainText
                                color: theme.textStrong
                                font.family: runtime.fontSans
                                font.pixelSize: theme.fontSize(14)
                                font.weight: result.ListView.isCurrentItem ? Font.DemiBold : Font.Normal
                            }

                            MarqueeText {
                                width: parent.width
                                visible: modelData.genericName && modelData.genericName.length > 0
                                text: modelData.genericName
                                textFormat: Text.PlainText
                                color: theme.textMuted
                                font.family: runtime.fontSans
                                font.pixelSize: theme.fontSize(11)
                            }
                        }

                        Item {
                            id: resultTail
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(theme.fontSize(122), resultShortcut.implicitWidth + moreAction.implicitWidth + theme.spacing2 * 2)
                            height: parent.height

                            KeyChord {
                                id: resultShortcut
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.rightMargin: moreAction.visible ? moreAction.width + theme.spacing2 : 0
                                shortcut: result.modelData.key.length > 0 ? result.modelData.key : (result.ListView.isCurrentItem ? "↵ " + (palette.nested && palette.activeView ? palette.activeView.primaryLabel : "RUN") : "")
                                fontFamily: runtime.fontMono
                                fontSize: theme.fontSize(11)
                                textColor: result.ListView.isCurrentItem ? theme.readableColor(theme.choiceColor, theme.selectionFill) : theme.textMuted
                            }
                        }
                    }

                    StateLayer {
                        theme: card.theme
                        motion: card.motion
                        cornerRadius: card.theme.radiusMedium
                        // Do not select a new row when search results move beneath a stationary pointer.
                        onPositionChanged: results.currentIndex = result.index
                        onActivated: {
                            results.currentIndex = result.index;
                            palette.launchCurrent(false);
                        }
                    }

                    ShellAction {
                        id: moreAction
                        anchors.right: parent.right
                        anchors.rightMargin: theme.spacing2
                        anchors.verticalCenter: parent.verticalCenter
                        width: implicitWidth
                        height: implicitHeight
                        visible: !palette.actionMode && result.ListView.isCurrentItem && !palette.parameterTarget
                        runtime: palette.runtime
                        theme: palette.theme
                        motion: palette.motion
                        compact: true
                        iconOnly: true
                        icon: "󰍉"
                        // Always show one measured icon/keycap group; a
                        // name-mode transition must not stack and clip it.
                        title: ""
                        Accessible.name: "More actions"
                        inlineIconHint: true
                        shortcut: search.activeFocus ? palette.runtime.shellHint("CommandPalette.actionMenu") : palette.runtime.shellHint("CommandPalette.resultActions")
                        onActivated: {
                            results.currentIndex = result.index;
                            palette.openActions();
                        }
                    }
                }

                Text {
                    anchors.centerIn: parent
                    visible: displayedModel.values.length === 0
                    text: palette.nested && palette.activeView ? palette.activeView.emptyMessage : palette.parameterTarget ? "ENTER A VALUE" : !palette.actionMode && !search.text.trim() && palette.searchScope === "unified" ? "Type to search applications and desktop actions" : "NO MATCHES"
                    color: theme.textMuted
                    font.family: runtime.fontSans
                    font.pixelSize: theme.fontSize(12)
                    font.letterSpacing: 1.5
                }
            }

            KeyboardOwnership {
                id: detailKeyboardOwner
                focusRoot: nestedDetails.item
            }

            Loader {
                id: nestedDetails
                enabled: !palette.helpOpen
                readonly property string requestedSource: palette.activeView ? palette.activeView.detailSource : ""
                active: !palette.promptActive && palette.nested && !!palette.activeView && palette.activeView.detailsOpen && (!!palette.activeView.detailsComponent || requestedSource.length > 0)
                visible: active
                sourceComponent: active && !requestedSource ? palette.activeView.detailsComponent : null
                function loadDetails(): void {
                    if (active && requestedSource)
                        setSource(requestedSource, {
                            panel: palette.activeView,
                            runtime: palette.runtime,
                            theme: palette.theme,
                            motion: palette.motion
                        });
                }
                onActiveChanged: if (active)
                    Qt.callLater(loadDetails)
                onRequestedSourceChanged: if (active)
                    Qt.callLater(loadDetails)
                Keys.priority: Keys.AfterItem
                Keys.onPressed: event => {
                    if (event.key === palette.runtime.shellKeyCode("palette", "Escape") && !event.isAutoRepeat) {
                        palette.dismissOrReset();
                        event.accepted = true;
                    }
                }
                anchors {
                    top: nestedToolbar.visible ? nestedToolbar.bottom : searchBox.bottom
                    bottom: detailOverflow.visible ? detailOverflow.top : footer.top
                    left: parent.left
                    right: parent.right
                    topMargin: theme.spacing3
                    bottomMargin: theme.spacing3
                }
                onLoaded: if (item)
                    item.forceActiveFocus()
            }

            Connections {
                target: nestedDetails.item
                ignoreUnknownSignals: true
                function onBackRequested(): void {
                    palette.dismissOrReset();
                }
            }

            Loader {
                id: nestedPreview
                active: !palette.promptActive && palette.nested && !!palette.activeView && !!palette.activeView.previewComponent && palette.activeView.previewVisible && !palette.activeView.detailsOpen && !palette.actionMode && card.width >= theme.fontSize(875)
                visible: active
                sourceComponent: active ? palette.activeView.previewComponent : null
                anchors {
                    top: nestedToolbar.visible ? nestedToolbar.bottom : searchBox.bottom
                    bottom: footer.top
                    right: parent.right
                    topMargin: theme.spacing3
                    bottomMargin: theme.spacing3
                }
                width: active ? Math.max(theme.fontSize(230), parent.width * 0.38) : 0
            }

            KeyHintStrip {
                id: detailOverflow
                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: footer.top
                    bottomMargin: theme.spacing1
                }
                runtime: palette.runtime
                theme: palette.theme
                hints: []
                ownerRoot: nestedDetails.item
                includeDisplacedActions: true
                visible: !palette.promptActive && !!palette.activeView && palette.activeView.detailsOpen && presentedHints.length > 0
            }

            Row {
                id: footer
                visible: !palette.promptActive

                anchors {
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                }

                Text {
                    id: resultCount
                    text: palette.copyFeedback || (palette.nested && palette.activeView && palette.activeView.feedback) || (!palette.actionMode && !search.text.trim() && palette.searchScope === "unified" && displayedModel.values.length === 0 ? "SEARCH TO BEGIN" : displayedModel.values.length + (palette.actionMode ? " ACTIONS" : " RESULTS"))
                    color: theme.textMuted
                    font.family: runtime.fontSans
                    font.pixelSize: theme.fontSize(10)
                    font.letterSpacing: 1.2
                }

                KeyHintStrip {
                    width: Math.max(1, parent.width - resultCount.implicitWidth - theme.spacing2)
                    runtime: palette.runtime
                    theme: palette.theme
                    hints: palette.activeView && palette.activeView.detailsOpen ? [
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.select"),
                            label: palette.activeView.detailSelectionLabel,
                            visible: palette.activeView.detailSelectionLabel.length > 0
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.detailAdjust"),
                            label: "Adjust",
                            visible: palette.activeView.detailAdjustable
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.detailPage"),
                            label: "Page",
                            visible: palette.activeView.detailPaging
                        }
                    ].filter(entry => entry.visible) : palette.actionMode ? [
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.actionMenu"),
                            label: "Results"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.select"),
                            label: "Select"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.back"),
                            label: "Back"
                        }
                    ] : search.activeFocus ? [
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.navigateSearch"),
                            label: "Select"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.navigate"),
                            label: "Results"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.actionMenu"),
                            label: "Actions",
                            visible: results.currentIndex < 0 || !!palette.parameterTarget
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.closeAll"),
                            label: "Close"
                        }
                    ] : [
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.selectResults"),
                            label: "Select"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.pageResults"),
                            label: "Page"
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.resultActions"),
                            label: "Actions",
                            visible: results.currentIndex < 0 || !!palette.parameterTarget
                        },
                        {
                            shortcut: palette.runtime.shellHint("CommandPalette.resultBack"),
                            label: "Back"
                        }
                    ]
                }
            }
        }

        WidgetHelp {
            id: paletteHelp
            ownsKeyboard: false
            anchors.fill: parent
            keyboardScroll: true
            runtime: palette.runtime
            theme: palette.theme
            motion: palette.motion
            open: palette.helpOpen && !palette.promptActive
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                if (!palette.helpOpen)
                    return;
                palette.handleHelpKey(event.key, event.modifiers, event.isAutoRepeat);
                event.accepted = true;
            }
            title: palette.nested && palette.activeView ? palette.activeView.title + " controls" : "Command palette controls"
            bindings: [
                {
                    key: palette.runtime.shellHint("CommandPalette.legendModes"),
                    action: "Choose search mode",
                    visible: !palette.nested && !palette.actionMode && !palette.parameterTarget
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.legendTab"),
                    action: "Switch search and results",
                    visible: !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: search.activeFocus ? palette.runtime.shellHint("CommandPalette.navigateSearch") : palette.runtime.shellHint("CommandPalette.legendSelect"),
                    action: "Move through results",
                    visible: !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.legendPage"),
                    action: "Half-page through results",
                    visible: !search.activeFocus && !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.legendEnter"),
                    action: palette.nested && palette.activeView ? "Run selected " + palette.activeView.title + " action" : "Run selected result",
                    visible: !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.legendShiftEnter"),
                    action: "Run without closing",
                    visible: !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.actionMenu"),
                    action: "Selected result actions",
                    visible: !(palette.activeView && palette.activeView.detailsOpen)
                },
                {
                    key: palette.runtime.shellHint("CommandPalette.back"),
                    action: palette.activeView && palette.activeView.detailsOpen ? "Back to results" : palette.nested && palette.activeView ? "Back or close " + palette.activeView.title : "Close help or palette"
                }
            ].filter(entry => entry.visible !== false).concat(palette.nested && palette.activeView ? palette.activeView.detailsOpen ? palette.activeView.detailsHelpBindings || [] : palette.activeView.toolbarActions.filter(action => !!action.actionId).map(action => ({
                        key: palette.runtime.shellHint(action.actionId),
                        action: action.title
                    })) : [])
            onDismissed: palette.dismissOrReset()
        }
    }
}
