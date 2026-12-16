pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "ContextActions.js" as ContextActions

PaletteView {
    id: historyPanel
    title: "Clipboard History"
    placeholder: "Search clipboard history…"
    primaryLabel: copyProcess.running ? "COPYING" : historyFailed ? "RETRY" : "COPY"
    minimumHeight: 590
    maximumHeight: 810
    emptyMessage: queryProcess.running ? "LOADING HISTORY" : query.length ? "NO MATCHES" : "CLIPBOARD HISTORY IS EMPTY"
    feedback: copyFeedback || (historyFailed ? "HISTORY LOAD FAILED" : "")
    previewVisible: !!currentEntry
    previewComponent: Component {
        ClipboardPreview {
            panel: historyPanel
            runtime: historyPanel.runtime
            theme: historyPanel.theme
            motion: historyPanel.motion
        }
    }
    toolbarActions: [
        {
            action: "all",
            actionId: "ClipboardPaletteView.all",
            title: "All",
            icon: "󰅌",
            active: historyPanel.kindFilter === "all"
        },
        {
            action: "TEXT",
            actionId: "ClipboardPaletteView.text",
            title: "Text",
            icon: "󰉿",
            active: historyPanel.kindFilter === "TEXT"
        },
        {
            action: "IMAGE",
            actionId: "ClipboardPaletteView.images",
            title: "Images",
            icon: "󰈙",
            active: historyPanel.kindFilter === "IMAGE"
        },
        {
            action: "pinned",
            actionId: "ClipboardPaletteView.pinned",
            title: "Pinned",
            icon: "󰆓",
            active: historyPanel.kindFilter === "pinned"
        },
        {
            action: "clear",
            actionId: "ClipboardPaletteView.clear",
            title: "Clear History",
            icon: "󰆴"
        }
    ]
    onToolbarAction: action => {
        if (action === "clear")
            historyPanel.confirmClear();
        else
            historyPanel.kindFilter = action;
    }
    toolbarHeight: 44
    property bool visibleNow: false
    property var historyEntries: []
    property bool refreshQueued: false
    property bool historyFailed: false
    property bool previewFailed: false
    property string kindFilter: "all"
    property bool hideAfterCopy: false
    property string copyFeedback: ""
    property string operationAction: ""
    property string previewText: ""
    property var previewTextEntryId: -1
    property string previewImagePath: ""
    property var previewJobId: -1
    property string previewJobKind: ""
    readonly property var currentEntry: selectedEntry
    readonly property string selectedText: currentEntry && currentEntry.kind === "TEXT" ? (previewTextEntryId === currentEntry.id ? previewText : currentEntry.preview) : ""
    readonly property var filteredEntries: ContextActions.historyFilter(historyEntries, query, kindFilter)
    entries: (historyFailed ? [
            {
                id: "__retry__",
                name: "Retry Clipboard History",
                genericName: "Could not load ordinary history",
                icon: "view-refresh",
                kind: "action",
                key: ""
            }
        ] : []).concat(filteredEntries.filter(entry => !historyFailed || entry.pinned).map(entry => Object.assign({}, entry, {
            name: entry.preview || "[empty entry]",
            genericName: (entry.pinned ? "Pinned · " : "") + entry.kind,
            icon: entry.kind === "IMAGE" ? "image-x-generic" : entry.kind === "TEXT" ? "text-x-generic" : "application-octet-stream",
            key: ""
        })))

    onActivated: (entry, keepOpen) => {
        if (entry.id === "__retry__")
            historyPanel.refresh();
        else
            historyPanel.copyEntry(entry, !keepOpen);
    }
    onActionExecuted: (entry, action, keepOpen) => historyPanel.executeClipboardAction(entry, action, keepOpen)

    function activateMissing(): void {
        copyFeedback = queryProcess.running ? "LOADING HISTORY" : historyFailed ? "HISTORY LOAD FAILED" : "NO RESULT SELECTED";
    }

    function entered(): void {
        visibleNow = true;
        kindFilter = "all";
        copyFeedback = "";
        refresh();
        previewTimer.restart();
    }

    function suspend(): void {
        leaving();
    }

    function resume(): void {
        visibleNow = true;
        refresh();
        previewTimer.restart();
    }

    function leaving(): void {
        visibleNow = false;
        refreshQueued = false;
        clipboardChangeDebounce.stop();
        if (!previewProcess.running)
            clearPreviewFiles();
    }

    function confirmClear(): void {
        if (operationProcess.running || copyProcess.running || queryProcess.running) {
            copyFeedback = "OPERATION IN PROGRESS";
            return;
        }
        if (historyEntries.length === 0) {
            copyFeedback = "CLIPBOARD HISTORY IS EMPTY";
            return;
        }
        promptRequested({
            id: -12,
            kind: "choice",
            title: "Clear clipboard history?",
            choices: [
                {
                    value: "cancel",
                    label: "Keep clipboard history"
                },
                {
                    value: "wipe",
                    label: "Clear history · keep pinned entries"
                },
                {
                    value: "wipe-all",
                    label: "Delete all entries · including pins"
                }
            ]
        });
    }

    function respondToPrompt(promptId: int, value: string, cancelled: bool): void {
        if (promptId !== -12 || cancelled || !["wipe", "wipe-all"].includes(value))
            return;
        if (operationProcess.running || copyProcess.running || !runtime.clipboardOperations) {
            copyFeedback = "OPERATION IN PROGRESS";
            return;
        }
        operationAction = value;
        copyFeedback = "CLEARING HISTORY";
        operationProcess.exec([runtime.clipboardOperations, value]);
    }

    function actionsFor(entry): var {
        if (entry && entry.id === "__retry__")
            return [
                {
                    kind: "paletteAction",
                    action: "retry",
                    name: "Retry Clipboard History",
                    icon: "view-refresh",
                    key: ""
                }
            ];
        return ContextActions.clipboardActions(entry, !!(entry && entry.id === previewTextEntryId && ContextActions.safeWebUrl(previewText)));
    }

    // Also observe directory creation: FileView cannot watch a database
    // that does not exist on a fresh installation.
    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/cliphist"
        watchChanges: historyPanel.visibleNow
        preload: false
        printErrors: false
        onFileChanged: clipboardChangeDebounce.restart()
    }

    FileView {
        path: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/cliphist/db"
        watchChanges: historyPanel.visibleNow
        preload: false
        printErrors: false
        onFileChanged: clipboardChangeDebounce.restart()
    }

    Timer {
        id: clipboardChangeDebounce
        interval: 500
        onTriggered: {
            if (historyPanel.visibleNow)
                historyPanel.refresh();
        }
    }

    property StdioCollector queryOutput: StdioCollector {}
    property StdioCollector queryError: StdioCollector {}
    property StdioCollector copyError: StdioCollector {}
    property StdioCollector operationError: StdioCollector {}
    property Process operationProcess: Process {
        stderr: historyPanel.operationError
        onExited: (exitCode, exitStatus) => {
            if (exitCode !== 0)
                historyPanel.copyFeedback = "OPERATION FAILED";
            else if (historyPanel.operationAction === "wipe-all")
                historyPanel.copyFeedback = "ALL ENTRIES DELETED";
            else if (historyPanel.operationAction === "wipe")
                historyPanel.copyFeedback = "HISTORY CLEARED · PINS KEPT";
            else
                historyPanel.copyFeedback = "UPDATED";
            historyPanel.operationAction = "";
            historyPanel.refresh();
        }
    }

    property Process queryProcess: Process {
        stdout: historyPanel.queryOutput
        stderr: historyPanel.queryError

        onExited: (exitCode, exitStatus) => {
            historyPanel.historyFailed = exitCode !== 0;
            if (exitCode === 0) {
                historyPanel.historyEntries = historyPanel.parseHistory(historyPanel.queryOutput.text);
                if (historyPanel.copyFeedback === "HISTORY LOAD FAILED")
                    historyPanel.copyFeedback = "";
            } else {
                historyPanel.historyEntries = historyPanel.parseHistory(historyPanel.queryOutput.text).filter(entry => entry.pinned);
                historyPanel.copyFeedback = "HISTORY LOAD FAILED · PINS AVAILABLE";
            }
            if (historyPanel.refreshQueued) {
                historyPanel.refreshQueued = false;
                Qt.callLater(() => {
                    if (historyPanel.visibleNow)
                        historyPanel.refresh();
                });
            }
        }
    }

    property StdioCollector previewOutput: StdioCollector {}
    property Process previewProcess: Process {
        stdout: historyPanel.previewOutput
        onExited: (exitCode, exitStatus) => {
            if (historyPanel.currentEntry && historyPanel.currentEntry.id === historyPanel.previewJobId)
                historyPanel.previewFailed = exitCode !== 0;
            if (exitCode === 0 && historyPanel.currentEntry && historyPanel.visibleNow && historyPanel.currentEntry.id === historyPanel.previewJobId && (historyPanel.previewJobKind === "text" || historyPanel.currentEntry.kind === "IMAGE")) {
                if (historyPanel.previewJobKind === "text") {
                    historyPanel.previewText = historyPanel.previewOutput.text.slice(0, 8192);
                    historyPanel.previewTextEntryId = historyPanel.previewJobId;
                } else
                    historyPanel.previewImagePath = historyPanel.previewOutput.text.trim();
            }
            if (historyPanel.currentEntry && historyPanel.visibleNow && (historyPanel.currentEntry.id !== historyPanel.previewJobId || (historyPanel.currentEntry.kind === "IMAGE" && historyPanel.previewJobKind !== "image")))
                previewTimer.restart();
            if (!historyPanel.visibleNow)
                historyPanel.clearPreviewFiles();
        }
    }

    Timer {
        id: previewTimer
        // Coalesce rapid navigation within one event loop, not 100 ms.
        interval: 0
        onTriggered: historyPanel.loadPreview()
    }

    onPreviewTextChanged: actionsChanged()
    onPreviewTextEntryIdChanged: actionsChanged()

    onCurrentEntryChanged: {
        previewTextEntryId = -1;
        previewText = "";
        previewImagePath = "";
        previewFailed = false;
        if (visibleNow)
            previewTimer.restart();
    }

    function loadPreview(): void {
        if (!visibleNow || !currentEntry || runtime.clipboardPreview.length === 0 || previewProcess.running)
            return;
        if (currentEntry.kind !== "TEXT" && currentEntry.kind !== "IMAGE")
            return;
        previewJobId = currentEntry.id;
        previewJobKind = currentEntry.kind === "TEXT" ? "text" : "image";
        if (previewJobKind === "text")
            previewProcess.exec(currentEntry.pinned ? [runtime.clipboardOperations, "read", String(previewJobId)] : [runtime.cliphist, "decode", String(previewJobId)]);
        else
            previewProcess.exec([runtime.clipboardPreview, "image", String(previewJobId)]);
    }

    function clearPreviewFiles(): void {
        previewImagePath = "";
        previewTextEntryId = -1;
        previewText = "";
        if (runtime.clipboardPreview.length > 0)
            Quickshell.execDetached([runtime.clipboardPreview, "clear"]);
    }

    property Process copyProcess: Process {
        stderr: historyPanel.copyError
        onExited: (exitCode, exitStatus) => {
            const success = exitCode === 0;
            historyPanel.copyFeedback = success ? "COPIED" : "COPY FAILED";
            if (success && historyPanel.hideAfterCopy)
                historyPanel.closeRequested();
            historyPanel.hideAfterCopy = false;
        }
    }

    function sanitisePreview(raw: string): var {
        const compact = raw.replace(/\r/g, " ").replace(/\n/g, " ").replace(/\s+/g, " ").trim();

        if (compact.length === 0)
            return {
                kind: "TEXT",
                preview: "[empty clipboard item]"
            };

        let suspicious = 0;
        const sample = compact.slice(0, 160);

        for (let i = 0; i < sample.length; i++) {
            const code = sample.charCodeAt(i);
            if (code === 0xfffd || code < 32 || (code >= 127 && code <= 159))
                suspicious++;
        }

        if (/^\[\[ binary data .* (png|jpeg|jpg|webp|gif|bmp) \d+x\d+ \]\]$/i.test(compact))
            return {
                kind: "IMAGE",
                preview: compact.slice(3, -3)
            };

        if (suspicious >= 3 || suspicious / sample.length > 0.08 || compact.startsWith("[[ binary data"))
            return {
                kind: "BINARY",
                preview: "[binary clipboard item]"
            };

        return {
            kind: "TEXT",
            preview: compact
        };
    }

    function parseHistory(output: string): var {
        const parsed = [];

        for (const line of output.split("\n")) {
            const tab = line.indexOf("\t");
            if (tab <= 0)
                continue;

            const identity = line.slice(0, tab);
            if (/^pin:[a-f0-9]{64}$/.test(identity)) {
                const next = line.indexOf("\t", tab + 1);
                if (next < 0)
                    continue;
                const kind = line.slice(tab + 1, next);
                if (!["TEXT", "IMAGE", "BINARY"].includes(kind))
                    continue;
                parsed.push({
                    id: identity,
                    kind: kind,
                    pinned: true,
                    preview: line.slice(next + 1)
                });
                continue;
            }
            if (!/^[0-9]+$/.test(identity))
                continue;
            const safe = sanitisePreview(line.slice(tab + 1));
            parsed.push({
                id: identity,
                kind: safe.kind,
                pinned: false,
                preview: safe.preview
            });
        }

        return parsed;
    }

    function refresh(): void {
        if (queryProcess.running) {
            refreshQueued = true;
            return;
        }
        if (runtime.clipboardOperations.length > 0)
            queryProcess.exec([runtime.clipboardOperations, "list"]);
        else if (runtime.cliphist.length > 0)
            queryProcess.exec([runtime.cliphist, "list"]);
    }

    function copyEntry(entry: var, closeOnSuccess: bool): bool {
        if (copyProcess.running) {
            copyFeedback = "COPY IN PROGRESS";
            return false;
        }
        if (!entry) {
            activateMissing();
            return false;
        }
        if (!runtime.clipboardOperations) {
            copyFeedback = "COPY UNAVAILABLE";
            return false;
        }
        hideAfterCopy = closeOnSuccess;
        copyFeedback = "COPYING";
        copyProcess.exec([runtime.clipboardOperations, "copy", String(entry.id)]);
        return true;
    }

    function executeClipboardAction(entry: var, action: string, keepOpen: bool): void {
        if (!entry)
            return;
        if (entry.id === "__retry__" && action === "retry") {
            refresh();
            return;
        }
        if (action === "copy") {
            copyEntry(entry, !keepOpen);
            return;
        }
        if (action === "openLink") {
            const url = entry.id === previewTextEntryId ? ContextActions.safeWebUrl(previewText) : "";
            if (url) {
                if (!keepOpen)
                    closeRequested();
                Quickshell.execDetached([runtime.urlOpen, url]);
            }
            return;
        }
        if (operationProcess.running || !runtime.clipboardOperations) {
            copyFeedback = "OPERATION IN PROGRESS";
            return;
        }
        const command = action === "pin" ? [runtime.clipboardOperations, "pin", String(entry.id), entry.kind] : action.startsWith("expire") ? [runtime.clipboardOperations, "expire", String(entry.id), action.slice("expire".length)] : ["unpin", "delete"].includes(action) ? [runtime.clipboardOperations, action, String(entry.id)] : null;
        if (!command)
            return;
        copyFeedback = "APPLYING";
        operationProcess.exec(command);
    }
}
