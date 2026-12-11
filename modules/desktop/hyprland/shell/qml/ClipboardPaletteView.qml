pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "ContextActions.js" as ContextActions

PaletteView {
    id: panel
    title: "Clipboard History"
    placeholder: "Search clipboard history…"
    primaryLabel: "COPY"
    minimumHeight: 590
    maximumHeight: 810
    emptyMessage: queryProcess.running ? "LOADING HISTORY" : query.length ? "NO MATCHES" : "CLIPBOARD HISTORY IS EMPTY"
    feedback: copyFeedback
    preview: clipboardPreview
    toolbar: clipboardFilters
    toolbarHeight: 34
    property bool visibleNow: false
    property var historyEntries: []
    property bool refreshQueued: false
    property string kindFilter: "all"
    property bool hideAfterCopy: false
    property bool privateCopyPending: false
    property string copyFeedback: ""
    property string previewText: ""
    property var previewTextEntryId: -1
    property string previewImagePath: ""
    property var previewJobId: -1
    property string previewJobKind: ""
    readonly property var currentEntry: selectedEntry
    readonly property string selectedText: currentEntry && currentEntry.kind === "TEXT" ? (previewTextEntryId === currentEntry.id ? previewText : currentEntry.preview) : ""
    readonly property var filteredEntries: ContextActions.historyFilter(historyEntries, query, kindFilter)
    entries: filteredEntries.map(entry => Object.assign({}, entry, {
            name: entry.preview || "[empty entry]",
            genericName: (entry.pinned ? "Pinned · " : "") + entry.kind,
            icon: entry.kind === "IMAGE" ? "image-x-generic" : entry.kind === "TEXT" ? "text-x-generic" : "application-octet-stream",
            key: ""
        }))

    onActivated: (entry, keepOpen) => panel.copyEntry(entry, !keepOpen)
    onActionExecuted: (entry, action, keepOpen) => panel.executeClipboardAction(entry, action, keepOpen)

    function entered(): void {
        visibleNow = true;
        kindFilter = "all";
        copyFeedback = "";
        refresh();
        previewTimer.restart();
    }

    function leaving(): void {
        visibleNow = false;
        refreshQueued = false;
        if (!previewProcess.running)
            clearPreviewFiles();
    }

    function actionsFor(entry): var {
        return ContextActions.clipboardActions(entry, !!(entry && entry.id === previewTextEntryId && ContextActions.safeWebUrl(previewText)));
    }

    property StdioCollector queryOutput: StdioCollector {}
    property StdioCollector queryError: StdioCollector {}
    property StdioCollector copyError: StdioCollector {}
    property StdioCollector operationError: StdioCollector {}
    property Process operationProcess: Process {
        stderr: panel.operationError
        onExited: (exitCode, exitStatus) => {
            panel.copyFeedback = exitCode === 0 ? "UPDATED" : "OPERATION FAILED";
            if (exitCode === 0)
                panel.refresh();
        }
    }

    property Process queryProcess: Process {
        stdout: panel.queryOutput
        stderr: panel.queryError

        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0)
                panel.historyEntries = panel.parseHistory(panel.queryOutput.text);
            else
                panel.historyEntries = [];
            if (panel.refreshQueued) {
                panel.refreshQueued = false;
                Qt.callLater(() => {
                    if (panel.visibleNow)
                        panel.refresh();
                });
            }
        }
    }

    property StdioCollector previewOutput: StdioCollector {}
    property Process previewProcess: Process {
        stdout: panel.previewOutput
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0 && panel.currentEntry && panel.visibleNow && panel.currentEntry.id === panel.previewJobId && (panel.previewJobKind === "text" || panel.currentEntry.kind === "IMAGE")) {
                if (panel.previewJobKind === "text") {
                    panel.previewText = panel.previewOutput.text.slice(0, 8192);
                    panel.previewTextEntryId = panel.previewJobId;
                } else
                    panel.previewImagePath = panel.previewOutput.text.trim();
            }
            if (panel.currentEntry && panel.visibleNow && (panel.currentEntry.id !== panel.previewJobId || (panel.currentEntry.kind === "IMAGE" && panel.previewJobKind !== "image")))
                previewTimer.restart();
            if (!panel.visibleNow)
                panel.clearPreviewFiles();
        }
    }

    Timer {
        id: previewTimer
        // Coalesce rapid navigation within one event loop, not 100 ms.
        interval: 0
        onTriggered: panel.loadPreview()
    }

    onPreviewTextChanged: actionsChanged()
    onPreviewTextEntryIdChanged: actionsChanged()

    onCurrentEntryChanged: {
        previewTextEntryId = -1;
        previewText = "";
        previewImagePath = "";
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
        stderr: panel.copyError
        onExited: (exitCode, exitStatus) => {
            const success = exitCode === 0;
            const incomplete = panel.privateCopyPending && exitCode === 3;
            panel.privateCopyPending = false;
            panel.copyFeedback = incomplete ? "COPIED · HISTORY NOT REMOVED" : success ? "COPIED" : "COPY FAILED";
            if (success && panel.hideAfterCopy)
                panel.closeRequested();
            panel.hideAfterCopy = false;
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
        if (!entry || copyProcess.running)
            return false;
        const tool = entry.pinned ? runtime.clipboardOperations : runtime.clipboardCopy;
        if (!tool)
            return false;
        hideAfterCopy = closeOnSuccess;
        copyFeedback = "COPYING";
        copyProcess.exec(entry.pinned ? [tool, "copy", entry.id] : [tool, String(entry.id)]);
        return true;
    }

    function executeClipboardAction(entry: var, action: string, keepOpen: bool): void {
        if (!entry)
            return;
        if (action === "copy") {
            copyEntry(entry, !keepOpen);
            return;
        }
        if (action === "privateCopy") {
            if (entry.pinned || entry.kind === "BINARY" || copyProcess.running || !runtime.clipboardOperations)
                return;
            hideAfterCopy = !keepOpen;
            privateCopyPending = true;
            copyFeedback = "COPYING ONCE · REMOVING HISTORY";
            copyProcess.exec([runtime.clipboardOperations, "private-copy", String(entry.id), entry.kind]);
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

    Component {
        id: clipboardFilters
        Row {
            height: 34
            spacing: panel.theme.spacing2
            Repeater {
                model: [
                    {
                        id: "all",
                        name: "All"
                    },
                    {
                        id: "TEXT",
                        name: "Text"
                    },
                    {
                        id: "IMAGE",
                        name: "Images"
                    },
                    {
                        id: "pinned",
                        name: "Pinned"
                    }
                ]
                delegate: ShellAction {
                    required property var modelData
                    width: Math.max(74, implicitWidth)
                    height: 34
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    title: modelData.name
                    active: panel.kindFilter === modelData.id
                    onActivated: panel.kindFilter = modelData.id
                }
            }
        }
    }

    Component {
        id: clipboardPreview
        ShellSurface {
            anchors.fill: parent
            theme: panel.theme
            motion: panel.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: panel.theme.radiusMedium
            clip: true

            Column {
                anchors {
                    fill: parent
                    margins: panel.theme.spacing4
                }
                spacing: panel.theme.spacing3

                ShellText {
                    width: parent.width
                    runtime: panel.runtime
                    theme: panel.theme
                    text: panel.currentEntry ? (panel.currentEntry.pinned ? "PINNED · " : "") + panel.currentEntry.kind : "SELECTED ITEM"
                    color: panel.theme.readableRoleColor("clipboard")
                    font.pixelSize: panel.theme.fontSize(12)
                    font.weight: Font.DemiBold
                }

                ShellSurface {
                    width: parent.width
                    height: Math.max(80, parent.height - panel.theme.fontSize(70))
                    theme: panel.theme
                    motion: panel.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: panel.theme.radiusMedium
                    clip: true

                    Flickable {
                        id: previewScroll
                        anchors {
                            fill: parent
                            margins: panel.theme.spacing3
                        }
                        visible: !!panel.currentEntry && panel.currentEntry.kind === "TEXT"
                        contentHeight: previewText.implicitHeight
                        contentWidth: width
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            id: previewText
                            width: previewScroll.width
                            text: panel.selectedText
                            wrapMode: Text.WrapAnywhere
                            color: panel.theme.textStrong
                            font.family: panel.runtime.fontMono
                            font.pixelSize: panel.theme.fontSize(12)
                            textFormat: Text.PlainText
                        }
                    }

                    Image {
                        anchors {
                            fill: parent
                            margins: panel.theme.spacing2
                        }
                        visible: !!panel.currentEntry && panel.currentEntry.kind === "IMAGE" && panel.previewImagePath.length > 0
                        source: panel.previewImagePath.length > 0 ? "file://" + panel.previewImagePath : ""
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectFit
                    }

                    ShellText {
                        anchors.centerIn: parent
                        width: parent.width - panel.theme.spacing5 * 2
                        visible: !!panel.currentEntry && panel.currentEntry.kind !== "TEXT" && panel.previewImagePath.length === 0
                        text: panel.currentEntry && panel.currentEntry.kind === "IMAGE" ? "Loading image preview…" : "No preview available"
                        runtime: panel.runtime
                        theme: panel.theme
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                        color: panel.theme.textMuted
                    }
                }
            }
        }
    }
}
