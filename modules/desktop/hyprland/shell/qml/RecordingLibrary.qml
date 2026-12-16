pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "DesktopIcons.js" as DesktopIcons
import Quickshell
import Quickshell.Io

Item {
    id: library

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    signal keyboardRequested

    readonly property var helpBindings: deletePending.length > 0 ? [
        {
            key: runtime.shellHint("RecordingLibrary.confirmDelete"),
            action: "Confirm move to Trash"
        },
        {
            key: runtime.shellHint("RecordingLibrary.cancelDelete"),
            action: "Cancel deletion"
        }
    ] : [
        {
            key: runtime.shellHint("SystemContent.legend.select_clip_half_page"),
            action: "Select clip / half-page",
            visible: entries.length > 0
        },
        {
            key: runtime.shellHint("RecordingLibrary.open"),
            action: "Open selected capture",
            visible: !!selectedEntry && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.edit"),
            action: selectedEntry?.isImage ? "Markup image" : "Trim video",
            visible: !!selectedEntry && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.copy"),
            action: "Copy selected image",
            visible: !!selectedEntry?.isImage && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.exportOpen"),
            action: "Export selected video",
            visible: !!selectedEntry && !selectedEntry.isImage && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.ocr"),
            action: "Select text or code in this capture",
            visible: !!selectedEntry && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.delete"),
            action: "Move selected capture to Trash",
            visible: !!selectedEntry && !isBusy
        },
        {
            key: runtime.shellHint("RecordingLibrary.refresh"),
            action: "Refresh captures"
        },
        {
            key: runtime.shellHint("SystemContent.legend.esc"),
            action: "Back to Controls"
        }
    ].filter(entry => entry.visible !== false)

    property bool open: false
    property bool exportOptionsOpen: false
    property string exportEntryName: ""
    property string exportFormat: "mp4"
    property string exportCodec: "libx264"
    property int exportFps: 0
    property int exportBitrate: 0
    property int exportQuality: 23
    property bool exportAudio: true
    property var entries: []
    property string listingSignature: ""
    property int selectedIndex: 0
    property string previewName: ""
    property string previewPath: ""
    property bool ocrVisible: false
    property string ocrText: ""
    property var ocrWords: []
    property int ocrImageWidth: 1
    property int ocrImageHeight: 1
    property string ocrRequestName: ""
    property string ocrRequestKind: "ocr"
    property string pendingTextName: ""
    property int wordSelectionStart: -1
    property int wordSelectionEnd: -1
    readonly property bool wordSelectionAvailable: wordSelectionStart >= 0 && wordSelectionEnd >= 0
    property alias deletePending: internalDeleteConfirmation.pending
    property string deletingName: ""
    property ConfirmationState deleteConfirmation: ConfirmationState {
        id: internalDeleteConfirmation
        onExpired: {
            library.statusText = "";
            library.statusError = false;
        }
    }
    property string statusText: ""
    property bool statusError: false
    property string locationCommand: ""
    readonly property bool foregroundBusy: editorRequestRunning || actionProcess.running || exportProcess.running || ocrProcess.running || (locationProcess.running && locationCommand !== "status")
    property bool editorRequestRunning: false
    property var destinations: ({
            screenshots: "",
            recordings: ""
        })
    function locationAction(action: string, kind: string): void {
        if (!runtime.captureLocations || locationProcess.running)
            return;
        locationCommand = action;
        locationProcess.exec([runtime.captureLocations, action, ...(kind ? [kind] : [])]);
    }
    Process {
        id: locationProcess
        stdout: StdioCollector {
            id: locationsOutput
        }
        stderr: StdioCollector {
            id: locationsError
        }
        onExited: (code, status) => {
            if (code === 0) {
                try {
                    const next = JSON.parse(locationsOutput.text);
                    const changed = next.screenshots !== library.destinations.screenshots || next.recordings !== library.destinations.recordings;
                    library.destinations = next;
                    if (changed && library.open) {
                        library.closeText();
                        library.deleteConfirmation.cancel();
                        library.entries = [];
                        library.listingSignature = "";
                        library.clearPreview();
                        library.refresh();
                    }
                } catch (_) {
                    library.statusError = true;
                    library.statusText = "Invalid capture location response";
                }
            } else {
                library.statusError = true;
                library.statusText = locationsError.text.trim() || "Capture location unavailable";
            }
            if (library.open)
                library.keyboardRequested();
        }
    }
    function handleLocationKey(key: int, modifiers: int, repeat: bool): bool {
        const actions = {
            "RecordingLibrary.imageDestination": "screenshots",
            "RecordingLibrary.videoDestination": "recordings",
            "RecordingLibrary.destinationDefaults": ""
        };
        const action = Object.keys(actions).find(name => runtime.shellMatchesHint(name, key, modifiers));
        if (!action)
            return false;
        if (!repeat && !isBusy && !ocrVisible)
            locationAction(actions[action] ? "choose" : "reset", actions[action]);
        return true;
    }
    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        const matches = action => runtime.shellMatchesHint(action, key, modifiers);
        const back = key === runtime.shellKeyCode("controls", "Backspace");
        const enter = key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter");
        if (deletePending.length > 0) {
            if (!autoRepeat && matches("RecordingLibrary.confirmDelete"))
                confirmDelete();
            else if (!autoRepeat && (matches("RecordingLibrary.cancelDelete") || back))
                cancelDelete();
            return true;
        }
        if (exportOptionsOpen)
            return handleExportKey(key, modifiers, autoRepeat);
        if (handleLocationKey(key, modifiers, autoRepeat))
            return true;
        if (ocrVisible) {
            const shifted = !!runtime.shellModifier("controls", "Shift", modifiers);
            const control = !!runtime.shellModifier("controls", "Control", modifiers);
            if (back || matches("RecordingLibrary.ocr")) {
                closeText();
                keyboardRequested();
            } else if (matches("RecordingLibrary.ocrSelectAll")) {
                selectAllWords();
            } else if (matches("RecordingLibrary.ocrCopy") || matches("RecordingLibrary.copy")) {
                copyHighlightedText();
            } else if (!control && runtime.shellNavigates("controls", "left", key, "all", modifiers)) {
                moveWordSelection(-1, shifted);
            } else if (!control && runtime.shellNavigates("controls", "right", key, "all", modifiers)) {
                moveWordSelection(1, shifted);
            } else {
                return false;
            }
            return true;
        }
        if (back)
            return false;
        if (runtime.shellNavigates("controls", "down", key, "all", modifiers))
            moveSelection(1);
        else if (runtime.shellNavigates("controls", "up", key, "all", modifiers))
            moveSelection(-1);
        else if (matches("RecordingLibrary.pageUp") || key === runtime.shellKeyCode("controls", "PageUp"))
            moveSelection(-4);
        else if (matches("RecordingLibrary.pageDown") || key === runtime.shellKeyCode("controls", "PageDown"))
            moveSelection(4);
        else if (matches("RecordingLibrary.delete")) {
            if (!autoRepeat)
                requestDelete();
        } else if (matches("RecordingLibrary.reveal")) {
            if (!autoRepeat)
                revealSelected();
        } else if (matches("RecordingLibrary.exportOpen")) {
            if (!autoRepeat)
                openExport();
        } else if (matches("RecordingLibrary.edit")) {
            if (!autoRepeat)
                editSelected();
        } else if (matches("RecordingLibrary.copy")) {
            if (!autoRepeat)
                copySelected();
        } else if (matches("RecordingLibrary.ocr")) {
            if (!autoRepeat)
                showText();
        } else if (matches("RecordingLibrary.qr")) {
            if (!autoRepeat)
                showQr();
        } else if (enter) {
            if (!autoRepeat)
                activateSelected();
        } else if (matches("RecordingLibrary.refresh")) {
            if (!autoRepeat)
                triggerRefresh();
        } else {
            return false;
        }
        return true;
    }
    readonly property var selectedEntry: entries.length > 0 ? entries[Math.max(0, Math.min(selectedIndex, entries.length - 1))] : null
    readonly property bool isBusy: listProcess.running || actionProcess.running || exportProcess.running || ocrProcess.running || locationProcess.running

    implicitHeight: 128 + statusBanner.implicitHeight + theme.spacing4 * 3 + 392 + footer.implicitHeight
    visible: open

    function formatBytes(value: real): string {
        return value >= 1048576 ? (value / 1048576).toFixed(1) + " MiB" : Math.max(0, Math.round(value / 1024)) + " KiB";
    }
    function timeLabel(value: real): string {
        if (!Number.isFinite(value) || value <= 0)
            return "DURATION UNKNOWN";
        const seconds = Math.floor(value);
        return Math.floor(seconds / 3600) > 0 ? Math.floor(seconds / 3600) + ":" + String(Math.floor(seconds / 60) % 60).padStart(2, "0") + ":" + String(seconds % 60).padStart(2, "0") : Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
    }
    function triggerRefresh(): void {
        refreshHeader.trigger();
    }
    function refresh(): void {
        if (!open || runtime.recordingLibrary.length === 0 || listProcess.running)
            return;
        listProcess.exec([runtime.recordingLibrary, "list"]);
    }
    function openView(): void {
        exportOptionsOpen = false;
        open = true;
        selectedIndex = 0;
        entries = [];
        listingSignature = "";
        deleteConfirmation.cancel();
        statusText = "";
        closeText();
        refresh();
        locationAction("status", "");
        keyboardRequested();
    }
    function queueText(name: string): void {
        if (!/^(?:Screenshot-[0-9]{8}-[0-9]{6}-[0-9]+\.(?:png|jpg)|Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(?:mp4|mkv|gif))$/.test(name))
            return;
        pendingTextName = name;
        if (open) {
            refresh();
            if (entries.some(entry => entry.name === name))
                Qt.callLater(openPendingText);
        }
    }

    function openPendingText(): void {
        if (!open || !pendingTextName || entries.length === 0)
            return;
        const name = pendingTextName;
        const index = entries.findIndex(entry => entry.name === name);
        if (index < 0) {
            // A refresh may still be replacing an older gallery snapshot.
            if (listProcess.running)
                return;
            pendingTextName = "";
            statusText = "CAPTURE NOT FOUND";
            statusError = true;
            return;
        }
        pendingTextName = "";
        choose(index);
        Qt.callLater(() => {
            if (open && selectedEntry && selectedEntry.name === name)
                showText();
        });
    }

    onEntriesChanged: if (pendingTextName)
        Qt.callLater(openPendingText)

    function closeView(): void {
        if (!open)
            return;
        exportOptionsOpen = false;
        open = false;
        deleteConfirmation.cancel();
        previewName = "";
        previewPath = "";
        closeText();
        if (!previewProcess.running)
            clearPreview();
        keyboardRequested();
    }
    function clearPreview(): void {
        previewPath = "";
        if (runtime.recordingLibrary.length > 0)
            Quickshell.execDetached([runtime.recordingLibrary, "clear-preview"]);
    }
    function parseListing(output: string): var {
        const result = [];
        for (const row of output.split("\n")) {
            const columns = row.split("\t");
            if (columns.length !== 4 || !/^(Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(?:mp4|mkv|gif)|Screenshot-[0-9]{8}-[0-9]{6}-[0-9]+\.(?:png|jpg))$/.test(columns[1]))
                continue;
            const size = Number(columns[2]);
            const modified = Number(columns[0]);
            const duration = Number(columns[3]);
            if (!Number.isFinite(size) || !Number.isFinite(modified) || !Number.isFinite(duration))
                continue;
            result.push({
                name: columns[1],
                isImage: columns[1].startsWith("Screenshot-"),
                size,
                modified,
                duration
            });
        }
        return result.slice(0, 100);
    }
    function choose(index: int): void {
        if (entries.length === 0)
            return;
        selectedIndex = Math.max(0, Math.min(entries.length - 1, index));
        deleteConfirmation.cancel();
        statusText = "";
        exportOptionsOpen = false;
        closeText();
    }
    function moveSelection(delta: int): void {
        choose(selectedIndex + delta);
    }
    function openSelected(): void {
        if (!selectedEntry || !open || isBusy || deletePending.length > 0)
            return;
        Quickshell.execDetached([runtime.recordingLibrary, "open", selectedEntry.name]);
        statusText = "OPEN REQUESTED · " + selectedEntry.name;
        statusError = false;
    }
    function revealSelected(): void {
        if (!selectedEntry || !open || isBusy || !runtime.recordingLibrary.length)
            return;
        Quickshell.execDetached([runtime.recordingLibrary, "reveal", selectedEntry.name]);
        statusText = "OPENING CAPTURE DIRECTORY · " + selectedEntry.name;
        statusError = false;
    }
    function openExport(): void {
        if (!open || !selectedEntry || selectedEntry.isImage || isBusy || deletePending.length > 0)
            return;
        exportEntryName = selectedEntry.name;
        exportFormat = runtime.captureEncoding.videoFormat || "mp4";
        exportCodec = runtime.captureEncoding.codec || "libx264";
        exportFps = 0;
        exportBitrate = 0;
        exportQuality = runtime.captureEncoding.videoQuality || 23;
        exportAudio = true;
        exportOptionsOpen = true;
        statusError = false;
        statusText = "CUSTOM EXPORT · SELECT CONTAINER, CODEC, RATE AND AUDIO";
        keyboardRequested();
    }
    function closeExport(): void {
        if (exportProcess.running)
            return;
        exportOptionsOpen = false;
        statusText = "";
        keyboardRequested();
    }
    function startExport(): void {
        if (!open || !exportOptionsOpen || !selectedEntry || selectedEntry.name !== exportEntryName || isBusy)
            return;
        statusError = false;
        statusText = "EXPORTING PRIVATE LOCAL CAPTURE…";
        exportProcess.exec([runtime.recordingLibrary, "export", exportEntryName, exportFormat, exportCodec, String(exportFps), String(exportBitrate), String(exportQuality), exportAudio && exportFormat !== "gif" ? "yes" : "no"]);
    }
    readonly property string nestedBackLabel: exportOptionsOpen ? (exportFpsEditor.editing || exportBitrateEditor.editing || exportQualityEditor.editing ? "Exit export field" : "Back to captures") : ocrVisible ? "Back to captures" : deletePending.length > 0 ? "Cancel deletion" : ""
    function cancelNested(): bool {
        if (exportOptionsOpen) {
            if (!cancelExportNested())
                closeExport();
        } else if (ocrVisible) {
            closeText();
        } else if (deletePending.length > 0) {
            cancelDelete();
        } else {
            return false;
        }
        keyboardRequested();
        return true;
    }

    function cancelExportNested(): bool {
        for (const editor of [exportFpsEditor, exportBitrateEditor, exportQualityEditor]) {
            if (editor.cancel())
                return true;
        }
        return false;
    }
    function handleExportKey(key: int, modifiers: int, repeat: bool): bool {
        if (!exportOptionsOpen)
            return false;
        if (exportFpsEditor.editing || exportBitrateEditor.editing || exportQualityEditor.editing)
            return false;
        for (const [action, button] of [["RecordingLibrary.exportFormat", formatAction], ["RecordingLibrary.exportCodec", codecAction], ["RecordingLibrary.exportAudio", audioAction], ["RecordingLibrary.exportRun", startExportAction], ["RecordingLibrary.exportCancel", cancelExportAction]]) {
            if (runtime.shellMatchesHint(action, key, modifiers)) {
                if (!repeat && button.visible)
                    button.trigger();
                return true;
            }
        }
        for (const [action, editor] of [["RecordingLibrary.exportFps", exportFpsEditor], ["RecordingLibrary.exportRate", exportBitrateEditor], ["RecordingLibrary.exportQuality", exportQualityEditor]]) {
            if (runtime.shellMatchesHint(action, key, modifiers)) {
                if (!repeat && editor.visible)
                    editor.beginEdit();
                return true;
            }
        }
        return true;
    }
    function editSelected(): void {
        if (!selectedEntry || !open || isBusy || runtime.recordingLibrary.length === 0)
            return;
        editorRequestRunning = true;
        editorRequestTimeout.restart();
        Quickshell.execDetached([runtime.recordingLibrary, "edit", selectedEntry.name]);
        statusText = "OPENING EDITOR · " + selectedEntry.name;
        statusError = false;
    }
    function copySelected(): void {
        if (!selectedEntry || !selectedEntry.isImage || isBusy)
            return;
        Quickshell.execDetached([runtime.recordingLibrary, "copy", selectedEntry.name]);
        statusText = "COPY REQUESTED · " + selectedEntry.name;
        statusError = false;
    }
    function closeText(): void {
        ocrVisible = false;
        wordSelectionStart = -1;
        wordSelectionEnd = -1;
        ocrText = "";
        ocrWords = [];
        ocrRequestName = "";
    }

    function parseWords(tsv: string): var {
        const words = [];
        for (const row of tsv.trim().split("\n").slice(1)) {
            const fields = row.split("\t");
            if (fields.length < 12 || fields[0] !== "5" || Number(fields[10]) < 0)
                continue;
            const [left, top, width, height] = fields.slice(6, 10).map(Number);
            const label = fields.slice(11).join("\t").trim();
            if (!label || ![left, top, width, height].every(Number.isFinite) || width <= 0 || height <= 0)
                continue;
            words.push({
                left,
                top,
                width,
                height,
                text: label,
                line: fields.slice(1, 5).join(":")
            });
        }
        return words;
    }

    function showText(): void {
        if (ocrVisible) {
            closeText();
            keyboardRequested();
            return;
        }
        if (!selectedEntry || isBusy || runtime.recordingLibrary.length === 0)
            return;
        statusText = selectedEntry.isImage ? "READING IMAGE TEXT…" : "READING VIDEO PREVIEW FRAME…";
        statusError = false;
        ocrRequestName = selectedEntry.name;
        ocrRequestKind = "ocr";
        ocrProcess.exec([runtime.recordingLibrary, "ocr", selectedEntry.name]);
    }
    function showQr(): void {
        if (ocrVisible) {
            closeText();
            keyboardRequested();
            return;
        }
        if (!selectedEntry || isBusy || runtime.recordingLibrary.length === 0)
            return;
        statusText = "DECODING QR CODES…";
        statusError = false;
        ocrRequestName = selectedEntry.name;
        ocrRequestKind = "qr";
        ocrProcess.exec([runtime.recordingLibrary, "qr", selectedEntry.name]);
    }

    function wordAt(x: real, y: real): int {
        if (ocrWords.length === 0 || previewImage.paintedWidth <= 0 || previewImage.paintedHeight <= 0)
            return -1;
        const px = x / Math.max(1, previewImage.paintedWidth) * ocrImageWidth;
        const py = y / Math.max(1, previewImage.paintedHeight) * ocrImageHeight;
        let closest = -1;
        let distance = Infinity;
        for (let i = 0; i < ocrWords.length; i++) {
            const word = ocrWords[i];
            const dx = Math.max(word.left - px, 0, px - word.left - word.width);
            const dy = Math.max(word.top - py, 0, py - word.top - word.height);
            const d = dx * dx + dy * dy;
            if (d < distance) {
                distance = d;
                closest = i;
            }
        }
        return distance <= (ocrImageWidth / Math.max(1, previewImage.paintedWidth) * 14) ** 2 ? closest : -1;
    }

    function selectWordAt(x: real, y: real, extend: bool): void {
        const index = wordAt(x, y);
        if (index < 0) {
            if (!extend) {
                wordSelectionStart = -1;
                wordSelectionEnd = -1;
            }
            return;
        }
        recognisedText.deselect();
        if (!extend || wordSelectionStart < 0)
            wordSelectionStart = index;
        wordSelectionEnd = index;
    }

    function moveWordSelection(direction: int, extend: bool): void {
        if (!ocrVisible || ocrWords.length === 0)
            return;
        const current = wordSelectionEnd >= 0 ? wordSelectionEnd : direction > 0 ? -1 : ocrWords.length;
        const next = Math.max(0, Math.min(ocrWords.length - 1, current + direction));
        recognisedText.deselect();
        if (!extend || wordSelectionStart < 0)
            wordSelectionStart = next;
        wordSelectionEnd = next;
    }

    function selectAllWords(): void {
        if (!ocrVisible || ocrWords.length === 0)
            return;
        recognisedText.deselect();
        wordSelectionStart = 0;
        wordSelectionEnd = ocrWords.length - 1;
    }

    function wordInSelection(index: int): bool {
        return wordSelectionAvailable && index >= Math.min(wordSelectionStart, wordSelectionEnd) && index <= Math.max(wordSelectionStart, wordSelectionEnd);
    }

    function highlightedText(): string {
        if (!wordSelectionAvailable)
            return "";
        const start = Math.min(wordSelectionStart, wordSelectionEnd);
        const end = Math.max(wordSelectionStart, wordSelectionEnd);
        let result = "";
        for (let i = start; i <= end; i++) {
            const word = ocrWords[i];
            if (!word)
                break;
            result += i === start ? "" : word.line === ocrWords[i - 1].line ? " " : "\n";
            result += word.text;
        }
        return result;
    }

    function copyHighlightedText(): void {
        if (wordSelectionAvailable) {
            wordCopyBuffer.selectAll();
            wordCopyBuffer.copy();
        } else if (recognisedText.selectedText.length > 0) {
            recognisedText.copy();
        } else {
            return;
        }
        statusText = "SELECTED TEXT COPIED";
        statusError = false;
    }

    function requestDelete(): void {
        if (!selectedEntry || isBusy || deletePending === selectedEntry.name)
            return;
        deleteConfirmation.request(selectedEntry.name);
        statusText = "Move to trash? Confirm with " + runtime.shellHint("RecordingLibrary.confirmDelete") + " within 5 seconds.";
        statusError = false;
    }
    function activateSelected(): void {
        // Only the explicit Enter confirmation path may commit a pending trash request.
        if (deletePending.length === 0)
            openSelected();
    }
    function confirmDelete(): void {
        if (!selectedEntry || deletePending !== selectedEntry.name || actionProcess.running)
            return;
        deletingName = deletePending;
        if (!deleteConfirmation.confirm(deletingName))
            return;
        statusText = "MOVING TO TRASH · " + deletingName;
        statusError = false;
        actionProcess.exec([runtime.recordingLibrary, "trash", deletingName]);
    }
    function cancelDelete(): void {
        deleteConfirmation.cancel();
        statusText = "";
        statusError = false;
    }

    Timer {
        id: editorRequestTimeout
        interval: 900
        onTriggered: library.editorRequestRunning = false
    }

    property StdioCollector listOutput: StdioCollector {}
    property Process listProcess: Process {
        stdout: library.listOutput
        onExited: (exitCode, exitStatus) => {
            if (!library.open)
                return;
            if (exitCode === 0) {
                const nextEntries = library.parseListing(library.listOutput.text);
                const nextSignature = JSON.stringify(nextEntries);
                // Replacing an identical JS-array model destroys and recreates
                // its Qt delegate metadata without any visible result. This
                // was racing recorder state changes and keyboard navigation.
                if (nextSignature === library.listingSignature) {
                    if (library.pendingTextName)
                        Qt.callLater(library.openPendingText);
                    return;
                }
                const previous = library.selectedEntry ? library.selectedEntry.name : "";
                const same = nextEntries.findIndex(entry => entry.name === previous);
                const nextIndex = Math.max(0, Math.min(nextEntries.length - 1, same >= 0 ? same : library.selectedIndex));
                Qt.callLater(() => {
                    if (!library.open || nextSignature === library.listingSignature)
                        return;
                    library.listingSignature = nextSignature;
                    library.entries = nextEntries;
                    library.selectedIndex = nextIndex;
                });
            } else {
                library.statusError = true;
                library.statusText = "CAPTURES UNAVAILABLE";
            }
        }
    }
    property StdioCollector previewOutput: StdioCollector {}
    property Process previewProcess: Process {
        stdout: library.previewOutput
        onExited: (exitCode, exitStatus) => {
            if (library.open && library.selectedEntry && library.selectedEntry.name === library.previewName && exitCode === 0) {
                const lines = library.previewOutput.text.trim().split("\n");
                library.previewPath = lines[0] || "";
            }
            if (library.open && library.selectedEntry && library.selectedEntry.name !== library.previewName)
                previewTimer.restart();
            if (!library.open)
                library.clearPreview();
        }
    }
    property StdioCollector ocrOutput: StdioCollector {}
    property StdioCollector ocrError: StdioCollector {}
    property Process ocrProcess: Process {
        stdout: library.ocrOutput
        stderr: library.ocrError
        onExited: (exitCode, exitStatus) => {
            if (!library.open || !library.selectedEntry || library.selectedEntry.name !== library.ocrRequestName)
                return;
            if (exitCode !== 0) {
                library.statusError = true;
                library.statusText = library.ocrError.text.trim() || "TEXT RECOGNITION FAILED";
                return;
            }
            try {
                const result = JSON.parse(library.ocrOutput.text);
                const words = library.parseWords(result.tsv);
                if (!result.text.trim() || (library.ocrRequestKind === "ocr" && words.length === 0))
                    throw new Error("No readable text in this capture");
                library.ocrImageWidth = result.width;
                library.ocrImageHeight = result.height;
                library.ocrText = result.text;
                library.ocrWords = words;
                library.wordSelectionStart = -1;
                library.wordSelectionEnd = -1;
                library.ocrVisible = true;
                library.statusError = false;
                library.statusText = library.ocrRequestKind === "qr" ? "QR DECODED · SELECT AND COPY CONTENT" : "SELECT TEXT IN THE PREVIEW OR RECOGNISED CONTENT";
                library.keyboardRequested();
            } catch (error) {
                library.statusError = true;
                library.statusText = library.ocrRequestKind === "qr" ? "NO QR CODE FOUND" : "NO READABLE TEXT FOUND";
            }
        }
    }
    property StdioCollector exportOutput: StdioCollector {}
    property StdioCollector exportError: StdioCollector {}
    property Process exportProcess: Process {
        stdout: library.exportOutput
        stderr: library.exportError
        onExited: (exitCode, exitStatus) => {
            library.statusError = exitCode !== 0;
            if (exitCode === 0) {
                const name = library.exportOutput.text.trim();
                library.statusText = /^Recording-[0-9]{8}-[0-9]{6}-[0-9]+\.(mp4|mkv|gif)$/.test(name) ? "EXPORTED · " + name : "EXPORT SAVED";
                library.exportOptionsOpen = false;
                library.refresh();
            } else {
                library.statusText = library.exportError.text.trim().slice(0, 150) || "CAPTURE EXPORT FAILED";
            }
            library.keyboardRequested();
        }
    }
    property Process actionProcess: Process {
        onExited: (exitCode, exitStatus) => {
            const deleted = library.deletingName;
            library.deletingName = "";
            library.deleteConfirmation.cancel();
            library.statusError = exitCode !== 0;
            library.statusText = exitCode === 0 ? "MOVED TO TRASH · " + deleted : "COULD NOT MOVE CAPTURE TO TRASH";
            if (exitCode === 0)
                library.refresh();
        }
    }
    Timer {
        id: previewTimer
        interval: 0
        onTriggered: library.loadPreview()
    }
    onSelectedEntryChanged: {
        // A list refresh can replace the metadata object without changing the
        // selected clip. Keep its decoded preview until the actual file changes.
        if (selectedEntry && previewName === selectedEntry.name)
            return;
        previewPath = "";
        if (open && selectedEntry)
            previewTimer.restart();
    }
    function loadPreview(): void {
        if (!open || !selectedEntry || previewProcess.running)
            return;
        previewName = selectedEntry.name;
        previewProcess.exec([runtime.recordingLibrary, "preview", previewName]);
    }

    DetailHero {
        id: hero
        width: parent.width
        runtime: library.runtime
        theme: library.theme
        motion: library.motion
        glyph: DesktopIcons.glyphFor("captures")
        glyphFont: "Symbols Nerd Font"
        glyphColor: library.theme.roleColor("capture")
        eyebrow: "Capture / Local library"
        title: "Captures"
        detail: library.entries.length + (library.entries.length === 1 ? " saved image or video" : " saved images and videos")
        actions: [
            ShellUtilityAction {
                id: refreshHeader
                enabled: !library.isBusy && !library.ocrVisible
                runtime: library.runtime
                theme: library.theme
                motion: library.motion
                icon: DesktopIcons.actionGlyph("refresh")
                title: "Refresh captures"
                shortcut: library.runtime.shellHint("RecordingLibrary.refresh")
                onActivated: library.refresh()
            }
        ]
    }

    PanelStatus {
        id: statusBanner
        anchors {
            top: hero.bottom
            left: parent.left
            right: parent.right
            topMargin: library.theme.spacing2
        }
        runtime: library.runtime
        theme: library.theme
        motion: library.motion
        message: library.statusText
        idleMessage: library.entries.length > 0 ? "Choose a capture to open or share" : "No saved captures"
        phase: library.statusError ? "error" : library.deletePending.length > 0 ? "warning" : library.isBusy || library.editorRequestRunning ? "busy" : "idle"
    }

    Row {
        id: panes
        anchors {
            top: statusBanner.bottom
            left: parent.left
            right: parent.right
            bottom: footer.top
            topMargin: library.theme.spacing3
            bottomMargin: library.theme.spacing3
        }
        spacing: library.theme.spacing3

        ShellSurface {
            id: listPane
            visible: !library.exportOptionsOpen && (!library.ocrVisible || panes.width >= 620)
            width: previewPane.visible ? Math.max(230, parent.width * 0.36) : parent.width
            height: parent.height
            theme: library.theme
            motion: library.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: library.theme.radiusMedium
            clip: true
            ListView {
                id: fileList
                anchors {
                    fill: parent
                    margins: library.theme.spacing2
                }
                // Numeric model avoids transient file objects becoming
                // delegate metaobjects during recorder finalisation.
                model: library.entries.length
                currentIndex: library.selectedIndex
                spacing: library.theme.spacing2
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                onCurrentIndexChanged: {
                    if (currentIndex >= 0)
                        positionViewAtIndex(currentIndex, ListView.Contain);
                }
                delegate: ShellSurface {
                    id: recordRow
                    required property int index
                    readonly property var entry: library.entries[index] || null
                    width: ListView.view.width
                    height: Math.max(72, library.theme.fontSize(66))
                    theme: library.theme
                    motion: library.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: library.theme.radiusMedium
                    selected: false
                    outlined: index === library.selectedIndex
                    fillColor: index === library.selectedIndex ? library.theme.selectionFill : library.theme.controlBase
                    borderColor: index === library.selectedIndex ? library.theme.focusColor : library.theme.subtleBorder
                    StateLayer {
                        theme: library.theme
                        motion: library.motion
                        selected: recordRow.index === library.selectedIndex
                        cornerRadius: library.theme.radiusMedium
                        onActivated: library.choose(recordRow.index)
                    }
                    Row {
                        anchors.fill: parent
                        anchors.margins: library.theme.spacing2
                        spacing: library.theme.spacing2
                        ShellSurface {
                            width: library.theme.fontSize(72)
                            height: parent.height
                            theme: library.theme
                            motion: library.motion
                            cornerRadius: library.theme.radiusSmall
                            surfaceLayer: ShellSurface.Group
                            clip: true
                            Text {
                                anchors.centerIn: parent
                                text: recordRow.entry && recordRow.entry.isImage ? "󰋩" : "󰕧"
                                color: library.theme.readableRoleColor(recordRow.entry && recordRow.entry.isImage ? "screenshot" : "capture")
                                font.family: "Symbols Nerd Font"
                                font.pixelSize: library.theme.iconLarge
                            }
                            Image {
                                anchors.fill: parent
                                visible: status === Image.Ready
                                source: recordRow.entry && recordRow.entry.isImage && library.destinations.screenshots ? "file://" + library.destinations.screenshots + "/" + recordRow.entry.name : ""
                                asynchronous: true
                                sourceSize.width: 160
                                sourceSize.height: 96
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                        Column {
                            width: Math.max(1, parent.width - library.theme.fontSize(72) - parent.spacing)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: library.theme.spacing1
                            MarqueeText {
                                width: parent.width
                                text: recordRow.entry ? recordRow.entry.name.replace(/^(Recording|Screenshot)-/, "") : ""
                                color: library.theme.textStrong
                                font.family: library.runtime.fontSans
                                font.pixelSize: library.theme.fontAction
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                text: library.formatBytes(recordRow.entry ? recordRow.entry.size : 0) + (recordRow.entry && recordRow.entry.isImage ? " · Image" : " · Video")
                                color: library.theme.textMuted
                                font.family: library.runtime.fontMono
                                font.pixelSize: library.theme.fontSupporting
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: !library.listProcess.running && library.entries.length === 0
                text: "No saved captures"
                color: library.theme.textMuted
                font.family: library.runtime.fontSans
                font.pixelSize: library.theme.fontSize(11)
            }
        }

        ShellSurface {
            id: previewPane
            visible: library.exportOptionsOpen || library.ocrVisible || panes.width >= 620
            width: Math.max(1, listPane.visible ? panes.width - listPane.width - panes.spacing : panes.width)
            height: parent.height
            theme: library.theme
            motion: library.motion
            surfaceLayer: ShellSurface.Group
            cornerRadius: library.theme.radiusMedium
            clip: true

            Flickable {
                visible: library.exportOptionsOpen
                anchors.fill: parent
                anchors.margins: library.theme.spacing3
                clip: true
                contentHeight: exportControls.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Column {
                    id: exportControls
                    width: parent.width
                    spacing: library.theme.spacing3
                    ShellText {
                        width: parent.width
                        runtime: library.runtime
                        theme: library.theme
                        text: "Export · " + library.exportEntryName
                        textRole: ShellText.Title
                        wrapMode: Text.WrapAnywhere
                    }
                    ShellText {
                        width: parent.width
                        runtime: library.runtime
                        theme: library.theme
                        text: "Create a local copy. The original remains unchanged; GIF has no audio."
                        textRole: ShellText.Supporting
                        wrapMode: Text.WordWrap
                    }
                    Flow {
                        width: parent.width
                        spacing: library.theme.spacing2
                        ShellAction {
                            id: formatAction
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            compact: true
                            title: "Format · " + library.exportFormat.toUpperCase()
                            icon: "󰈙"
                            essentialLabel: true
                            shortcut: library.runtime.shellHint("RecordingLibrary.exportFormat")
                            enabled: !library.exportProcess.running
                            onActivated: {
                                library.exportFormat = ({
                                        mp4: "mkv",
                                        mkv: "gif",
                                        gif: "mp4"
                                    })[library.exportFormat] || "mp4";
                                if (library.exportFormat === "gif")
                                    library.exportFps = Math.min(30, library.exportFps);
                            }
                        }
                        ShellAction {
                            id: codecAction
                            visible: library.exportFormat !== "gif"
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            compact: true
                            title: "Codec · " + (library.exportCodec === "libx265" ? "H.265" : "H.264")
                            icon: "󰕎"
                            essentialLabel: true
                            shortcut: library.runtime.shellHint("RecordingLibrary.exportCodec")
                            enabled: !library.exportProcess.running
                            onActivated: library.exportCodec = library.exportCodec === "libx264" ? "libx265" : "libx264"
                        }
                        ShellAction {
                            id: audioAction
                            visible: library.exportFormat !== "gif"
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            compact: true
                            title: "Audio · " + (library.exportAudio ? "Include" : "Exclude")
                            icon: "󰎆"
                            essentialLabel: true
                            shortcut: library.runtime.shellHint("RecordingLibrary.exportAudio")
                            enabled: !library.exportProcess.running
                            onActivated: library.exportAudio = !library.exportAudio
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: library.theme.spacing2
                        ShellEditableAction {
                            id: exportFpsEditor
                            width: Math.max(1, (parent.width - parent.spacing) / 2)
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            title: "Export frame rate"
                            readbackText: "FPS · " + (library.exportFps || (library.exportFormat === "gif" ? "12" : "Source"))
                            editShortcut: library.runtime.shellHint("RecordingLibrary.exportFps")
                            value: library.exportFps
                            minimum: 0
                            maximum: library.exportFormat === "gif" ? 30 : 120
                            unit: " FPS"
                            onValueCommitted: next => library.exportFps = Math.round(next)
                            onEditEnded: library.keyboardRequested()
                        }
                        ShellEditableAction {
                            id: exportBitrateEditor
                            visible: library.exportFormat !== "gif"
                            width: Math.max(1, (parent.width - parent.spacing) / 2)
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            title: "Video bitrate"
                            readbackText: library.exportBitrate === 0 ? "Bitrate · CRF" : "Bitrate · " + library.exportBitrate + " kbps"
                            editShortcut: library.runtime.shellHint("RecordingLibrary.exportRate")
                            value: library.exportBitrate
                            minimum: 0
                            maximum: 80000
                            unit: " kbps"
                            onValueCommitted: next => library.exportBitrate = Math.round(next) > 0 ? Math.max(250, Math.round(next)) : 0
                            onEditEnded: library.keyboardRequested()
                        }
                    }
                    ShellEditableAction {
                        id: exportQualityEditor
                        visible: library.exportFormat !== "gif" && library.exportBitrate === 0
                        width: parent.width
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        title: "Video quality"
                        readbackText: "CRF · " + library.exportQuality + " (lower is better)"
                        editShortcut: library.runtime.shellHint("RecordingLibrary.exportQuality")
                        value: library.exportQuality
                        minimum: 18
                        maximum: 40
                        onValueCommitted: next => library.exportQuality = Math.round(next)
                        onEditEnded: library.keyboardRequested()
                    }
                    Row {
                        width: parent.width
                        spacing: library.theme.spacing2
                        ShellAction {
                            id: startExportAction
                            width: (parent.width - parent.spacing) / 2
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            title: library.exportProcess.running ? "Exporting…" : "Export copy"
                            icon: DesktopIcons.actionGlyph("save")
                            shortcut: library.runtime.shellHint("RecordingLibrary.exportRun")
                            prominentAction: true
                            enabled: !library.isBusy
                            onActivated: library.startExport()
                        }
                        ShellAction {
                            id: cancelExportAction
                            width: (parent.width - parent.spacing) / 2
                            runtime: library.runtime
                            theme: library.theme
                            motion: library.motion
                            title: "Back"
                            icon: "󰁍"
                            shortcut: library.runtime.shellHint("RecordingLibrary.exportCancel")
                            enabled: !library.exportProcess.running
                            onActivated: library.closeExport()
                        }
                    }
                }
            }
            Column {
                visible: !library.exportOptionsOpen
                anchors {
                    fill: parent
                    margins: library.theme.spacing3
                }
                spacing: library.theme.spacing3
                ShellSurface {
                    width: parent.width
                    height: library.ocrVisible ? 162 : Math.max(180, previewPane.height * 0.55)
                    theme: library.theme
                    motion: library.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: library.theme.radiusMedium
                    clip: true
                    Image {
                        id: previewImage
                        anchors.fill: parent
                        source: library.previewPath.length > 0 ? "file://" + library.previewPath : ""
                        visible: library.previewPath.length > 0
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectFit
                    }
                    // Word rectangles use original pixel coordinates and are mapped
                    // through PreserveAspectFit, including the letterboxed margins.
                    Item {
                        id: textHighlights
                        visible: library.ocrVisible && previewImage.status === Image.Ready
                        x: previewImage.x + (previewImage.width - previewImage.paintedWidth) / 2
                        y: previewImage.y + (previewImage.height - previewImage.paintedHeight) / 2
                        width: previewImage.paintedWidth
                        height: previewImage.paintedHeight
                        clip: true
                        Repeater {
                            model: library.ocrWords
                            delegate: Rectangle {
                                id: wordHighlight
                                required property int index
                                required property var modelData
                                x: modelData.left / Math.max(1, library.ocrImageWidth) * textHighlights.width
                                y: modelData.top / Math.max(1, library.ocrImageHeight) * textHighlights.height
                                width: modelData.width / Math.max(1, library.ocrImageWidth) * textHighlights.width
                                height: modelData.height / Math.max(1, library.ocrImageHeight) * textHighlights.height
                                color: library.wordInSelection(index) ? Qt.rgba(library.theme.choiceColor.r, library.theme.choiceColor.g, library.theme.choiceColor.b, 0.50) : Qt.rgba(library.theme.choiceColor.r, library.theme.choiceColor.g, library.theme.choiceColor.b, 0.10)
                                border.width: library.wordInSelection(index) ? 1 : 0
                                border.color: library.theme.choiceColor
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.IBeamCursor
                            onPressed: mouse => library.selectWordAt(mouse.x, mouse.y, false)
                            onPositionChanged: mouse => {
                                if (pressed)
                                    library.selectWordAt(mouse.x, mouse.y, true);
                            }
                        }
                    }
                    Text {
                        anchors.centerIn: parent
                        visible: library.previewPath.length === 0
                        text: library.selectedEntry ? "󰕧" : "󰋼"
                        color: library.theme.roleColor("capture")
                        font.family: library.runtime.fontSans
                        font.pixelSize: library.theme.fontSize(38)
                    }
                }
                MarqueeText {
                    width: parent.width
                    text: library.selectedEntry ? (library.selectedEntry.isImage ? "IMAGE" : library.timeLabel(library.selectedEntry.duration)) + " · " + library.formatBytes(library.selectedEntry.size) : "SELECT A CAPTURE"
                    color: library.theme.textStrong
                    font.family: library.runtime.fontSans
                    font.pixelSize: library.theme.fontSize(11)
                    font.weight: Font.DemiBold
                }
                ShellSurface {
                    visible: library.ocrVisible
                    width: parent.width
                    height: Math.max(76, previewPane.height - 162 - 160)
                    theme: library.theme
                    motion: library.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: library.theme.radiusMedium
                    clip: true
                    Flickable {
                        id: ocrViewport
                        anchors {
                            fill: parent
                            margins: library.theme.spacing2
                        }
                        clip: true
                        contentWidth: Math.max(width, recognisedText.contentWidth)
                        contentHeight: Math.max(height, recognisedText.contentHeight)
                        boundsBehavior: Flickable.StopAtBounds
                        ScrollBar.vertical: ScrollBar {}
                        ScrollBar.horizontal: ScrollBar {}
                        TextArea {
                            id: recognisedText
                            width: Math.max(ocrViewport.width, implicitWidth)
                            height: Math.max(ocrViewport.height, contentHeight)
                            text: library.ocrText
                            readOnly: true
                            selectByMouse: true
                            persistentSelection: true
                            onSelectedTextChanged: {
                                if (selectedText.length > 0) {
                                    library.wordSelectionStart = -1;
                                    library.wordSelectionEnd = -1;
                                }
                            }
                            wrapMode: TextEdit.NoWrap
                            textFormat: TextEdit.PlainText
                            color: library.theme.textStrong
                            selectionColor: library.theme.selectionFill
                            selectedTextColor: library.theme.textStrong
                            font.family: library.runtime.fontSans
                            font.pixelSize: library.theme.fontSize(12)
                            background: null
                            Keys.onEscapePressed: event => {
                                if (!event.isAutoRepeat) {
                                    library.closeText();
                                    library.keyboardRequested();
                                }
                                event.accepted = true;
                            }
                        }
                    }
                    TextEdit {
                        id: wordCopyBuffer
                        visible: false
                        text: library.highlightedText()
                    }
                }
                Row {
                    visible: library.ocrVisible
                    width: parent.width
                    height: visible ? 34 : 0
                    spacing: library.theme.spacing2
                    ShellAction {
                        width: (parent.width - parent.spacing) / 2
                        height: 34
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        title: "Copy selection"
                        icon: DesktopIcons.actionGlyph("copy")
                        shortcut: library.runtime.shellHint("RecordingLibrary.copy")
                        enabled: recognisedText.selectedText.length > 0 || library.wordSelectionAvailable
                        onActivated: library.copyHighlightedText()
                    }
                    ShellAction {
                        width: (parent.width - parent.spacing) / 2
                        height: 34
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        title: "Done"
                        icon: DesktopIcons.actionGlyph("confirm")
                        shortcut: library.runtime.shellHint("RecordingLibrary.ocr")
                        onActivated: {
                            library.closeText();
                            library.keyboardRequested();
                        }
                    }
                }
                Flow {
                    visible: !library.ocrVisible
                    width: parent.width
                    spacing: library.theme.spacing2
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰏌"
                        iconOnly: true
                        inlineIconHint: true
                        title: "Open"
                        shortcut: library.runtime.shellHint("RecordingLibrary.open")
                        enabled: !!library.selectedEntry && !library.isBusy && library.deletePending.length === 0
                        onActivated: library.openSelected()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰉋"
                        title: "Open folder"
                        shortcut: library.runtime.shellHint("RecordingLibrary.reveal")
                        enabled: !!library.selectedEntry && !library.isBusy
                        onActivated: library.revealSelected()
                    }
                    ShellAction {
                        visible: !!library.selectedEntry && !library.selectedEntry.isImage
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰈔"
                        title: "Export"
                        shortcut: library.runtime.shellHint("RecordingLibrary.exportOpen")
                        enabled: !library.isBusy && library.deletePending.length === 0
                        onActivated: library.openExport()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰏫"
                        title: library.selectedEntry && library.selectedEntry.isImage ? "Markup" : "Trim"
                        shortcut: library.runtime.shellHint("RecordingLibrary.edit")
                        enabled: !!library.selectedEntry && !library.isBusy
                        onActivated: library.editSelected()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰆏"
                        iconOnly: true
                        inlineIconHint: true
                        title: "Copy"
                        shortcut: library.runtime.shellHint("RecordingLibrary.copy")
                        enabled: !!library.selectedEntry && library.selectedEntry.isImage && !library.isBusy
                        onActivated: library.copySelected()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰆴"
                        title: "Trash"
                        shortcut: library.runtime.shellHint("RecordingLibrary.delete")
                        enabled: !!library.selectedEntry && !library.isBusy && library.deletePending.length === 0
                        activeColor: library.theme.critical
                        onActivated: library.requestDelete()
                    }
                    ShellAction {
                        visible: library.deletePending.length > 0
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        title: "Confirm trash"
                        icon: DesktopIcons.actionGlyph("confirm")
                        actionId: "RecordingLibrary.confirmDelete"
                        onActivated: library.confirmDelete()
                    }
                    ShellAction {
                        visible: library.deletePending.length > 0
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        title: "Cancel"
                        icon: DesktopIcons.actionGlyph("cancel")
                        actionId: "RecordingLibrary.cancelDelete"
                        onActivated: library.cancelDelete()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰊄"
                        title: library.selectedEntry && library.selectedEntry.isImage ? "Select text" : "Frame text"
                        shortcut: library.runtime.shellHint("RecordingLibrary.ocr")
                        enabled: !!library.selectedEntry && !library.isBusy
                        onActivated: library.showText()
                    }
                    ShellAction {
                        width: Math.min(parent.width, implicitWidth)
                        height: implicitHeight
                        runtime: library.runtime
                        theme: library.theme
                        motion: library.motion
                        compact: true
                        horizontalCompact: true
                        icon: "󰀚"
                        title: "Decode QR"
                        shortcut: library.runtime.shellHint("RecordingLibrary.qr")
                        enabled: !!library.selectedEntry && !library.isBusy
                        onActivated: library.showQr()
                    }
                }
            }
        }
    }

    Column {
        id: footer
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
        }
        spacing: library.theme.spacing2
        ShellAction {
            visible: panes.width < 620 && !!library.selectedEntry
            width: parent.width
            height: visible ? 34 : 0
            runtime: library.runtime
            theme: library.theme
            motion: library.motion
            compact: true
            horizontalCompact: true
            title: library.ocrVisible ? "Back to captures" : library.selectedEntry && library.selectedEntry.isImage ? "Select image text" : "Select frame text"
            icon: library.ocrVisible ? "󰁍" : DesktopIcons.actionGlyph("edit")
            shortcut: library.runtime.shellHint("RecordingLibrary.ocr")
            enabled: !!library.selectedEntry && !library.isBusy
            onActivated: library.showText()
        }
        Row {
            id: destinationButtons
            visible: !library.ocrVisible
            width: parent.width
            spacing: library.theme.spacing2
            Repeater {
                model: [
                    {
                        action: "RecordingLibrary.imageDestination",
                        kind: "screenshots",
                        title: "Images · " + (library.destinations.screenshots || "Unavailable")
                    },
                    {
                        action: "RecordingLibrary.videoDestination",
                        kind: "recordings",
                        title: "Videos · " + (library.destinations.recordings || "Unavailable")
                    },
                    {
                        action: "RecordingLibrary.destinationDefaults",
                        kind: "",
                        title: "Reset locations"
                    }
                ]
                delegate: ShellAction {
                    required property var modelData
                    width: (destinationButtons.width - 2 * destinationButtons.spacing) * (modelData.kind ? 0.4 : 0.2)
                    height: implicitHeight
                    runtime: library.runtime
                    theme: library.theme
                    motion: library.motion
                    compact: true
                    horizontalCompact: true
                    title: modelData.title
                    icon: modelData.kind ? "" : DesktopIcons.actionGlyph("reset")
                    shortcut: library.runtime.shellHint(modelData.action)
                    enabled: !library.isBusy && !!library.runtime.captureLocations
                    onActivated: library.locationAction(modelData.kind ? "choose" : "reset", modelData.kind)
                }
            }
        }
        KeyHintStrip {
            width: parent.width
            runtime: library.runtime
            theme: library.theme
            hints: library.ocrVisible ? [
                {
                    shortcut: library.runtime.shellHint("RecordingLibrary.word"),
                    label: "Word"
                },
                {
                    shortcut: library.runtime.shellHint("RecordingLibrary.extend"),
                    label: "Extend"
                }
            ] : [
                {
                    shortcut: library.runtime.shellHint("RecordingLibrary.choose"),
                    label: "Choose"
                }
            ]
        }
    }
}
