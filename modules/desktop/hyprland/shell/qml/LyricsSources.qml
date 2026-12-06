pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Column {
    id: picker

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property LyricsState lyrics
    property bool expanded: false
    property int selectedIndex: 0
    readonly property var choices: [
        {
            id: 0,
            title: "Automatic selection",
            subtitle: "Choose the closest matching recording"
        },
        ...lyrics.candidates.map(candidate => ({
                    id: candidate.id,
                    title: candidate.artist + " · " + (candidate.album || "Unknown album"),
                    subtitle: ({
                            word: "Word-synced",
                            line: "Line-synced",
                            plain: "Untimed",
                            instrumental: "Instrumental",
                            unavailable: "No lyrics"
                        })[candidate.quality] + (candidate.duration > 0 ? " · " + Math.round(candidate.duration) + "s" : "")
                }))]
    spacing: theme.spacing2

    onChoicesChanged: selectedIndex = Math.max(0, Math.min(selectedIndex, choices.length - 1))

    function openPicker(): void {
        if (!lyrics.media.available || !lyrics.onlineEnabled)
            return;
        expanded = true;
        selectedIndex = Math.max(0, choices.findIndex(choice => choice.id === lyrics.selectedRecordId));
        lyrics.searchCandidates();
    }

    function closePicker(): bool {
        if (!expanded)
            return false;
        expanded = false;
        return true;
    }

    function choose(index: int): void {
        const choice = choices[index];
        if (!choice)
            return;
        if (choice.id === 0)
            lyrics.useAutomaticSource();
        else
            lyrics.chooseCandidate(choice.id);
        expanded = false;
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (runtime.shellMatchesHint("LyricsDetail.sources", key, modifiers)) {
            if (!autoRepeat)
                sourceAction.trigger();
            return true;
        }
        if (!expanded)
            return false;
        if (key === runtime.shellKeyCode("controls", "Escape") && modifiers === Qt.NoModifier)
            return closePicker();
        if (runtime.shellNavigates("controls", "up", key, "all", modifiers)) {
            selectedIndex = (selectedIndex + choices.length - 1) % choices.length;
            return true;
        }
        if (runtime.shellNavigates("controls", "down", key, "all", modifiers)) {
            selectedIndex = (selectedIndex + 1) % choices.length;
            return true;
        }
        if ((key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter")) && modifiers === Qt.NoModifier) {
            if (!autoRepeat)
                choose(selectedIndex);
            return true;
        }
        return true;
    }

    ShellAction {
        id: sourceAction
        width: implicitWidth
        height: implicitHeight
        runtime: picker.runtime
        theme: picker.theme
        motion: picker.motion
        compact: true
        horizontalCompact: true
        icon: DesktopIcons.actionGlyph("settings")
        title: picker.expanded ? "Hide recording choices" : "Choose recording"
        shortcut: picker.runtime.shellHint("LyricsDetail.sources")
        enabled: picker.lyrics.media.available && picker.lyrics.onlineEnabled
        onActivated: {
            if (picker.expanded)
                picker.closePicker();
            else
                picker.openPicker();
        }
    }

    Column {
        width: parent.width
        visible: picker.expanded
        spacing: picker.theme.spacing2
        ShellText {
            width: parent.width
            runtime: picker.runtime
            theme: picker.theme
            text: picker.lyrics.candidatesStatus === "loading" ? "Finding matching recordings…" : picker.lyrics.candidatesStatus === "error" ? "Could not load recording choices" : picker.lyrics.candidates.length === 0 && picker.lyrics.candidatesStatus === "ready" ? "No alternative recordings found" : "Select a recording and confirm"
            textRole: ShellText.Supporting
            wrapMode: Text.WordWrap
        }
        Repeater {
            id: choicesRepeater
            model: picker.choices
            delegate: ShellChoice {
                required property int index
                required property var modelData
                width: parent.width
                height: implicitHeight
                joined: false
                runtime: picker.runtime
                theme: picker.theme
                motion: picker.motion
                title: modelData.title
                subtitle: modelData.subtitle
                highlighted: picker.selectedIndex === index
                active: picker.lyrics.selectedRecordId === modelData.id
                enabled: modelData.id === 0 || picker.lyrics.candidatesStatus === "ready"
                onActivated: picker.choose(index)
            }
        }
    }
}
