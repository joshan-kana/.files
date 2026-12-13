pragma ComponentBehavior: Bound
import QtQuick

// Render one transient destination-owned prompt in the existing palette.
// Clear transient input on submission, cancellation and prompt changes.
FocusScope {
    id: prompt

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property var request: null
    property int selectedIndex: 0
    readonly property bool choosing: !!request && request.kind === "choice"
    readonly property var choices: request && request.choices ? request.choices : []
    readonly property string navigationHint: runtime.shellHint("CommandPalette.selectResults")

    signal submitted(int promptId, string value)
    signal cancelled(int promptId)

    onRequestChanged: {
        credential.text = "";
        selectedIndex = 0;
        if (request)
            Qt.callLater(() => prompt.focusInput());
    }

    function focusInput(): void {
        if (!request || !visible)
            return;
        if (choosing) {
            credential.focus = false;
            forceActiveFocus();
        } else {
            credential.forceActiveFocus();
        }
    }

    function submit(value: string): void {
        if (!request || !value.length)
            return;
        const id = request.id;
        credential.text = "";
        submitted(id, value);
    }

    function confirm(): void {
        if (choosing) {
            if (selectedIndex >= 0 && selectedIndex < choices.length)
                submit(choices[selectedIndex].value);
        } else {
            submit(credential.text);
        }
    }

    function cancel(): void {
        if (!request)
            return;
        const id = request.id;
        credential.text = "";
        cancelled(id);
    }

    Keys.onPressed: event => {
        if (prompt.runtime.shellMatchesHint("CommandPalette.promptCancel", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                prompt.cancel();
        } else if (prompt.choosing && prompt.runtime.shellNavigates("palette", "up", event.key, "all", event.modifiers)) {
            prompt.selectedIndex = Math.max(0, prompt.selectedIndex - 1);
        } else if (prompt.choosing && prompt.runtime.shellNavigates("palette", "down", event.key, "all", event.modifiers)) {
            prompt.selectedIndex = Math.min(prompt.choices.length - 1, prompt.selectedIndex + 1);
        } else if (prompt.choosing && prompt.runtime.shellMatchesHint("CommandPalette.promptConfirm", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                prompt.confirm();
        } else if (prompt.choosing && event.modifiers === Qt.NoModifier) {
            let index = -1;
            for (let i = 0; i < Math.min(9, prompt.choices.length); i++) {
                if (event.key === prompt.runtime.shellKeyCode("palette", String(i + 1))) {
                    index = i;
                    break;
                }
            }
            if (index < 0)
                return;
            if (!event.isAutoRepeat)
                prompt.submit(prompt.choices[index].value);
        } else {
            return;
        }
        event.accepted = true;
    }

    Column {
        width: parent.width
        anchors.verticalCenter: parent.verticalCenter
        spacing: prompt.theme.spacing3

        Text {
            width: parent.width
            text: prompt.request ? prompt.request.title : ""
            color: prompt.theme.textStrong
            font.family: prompt.runtime.fontSans
            font.pixelSize: prompt.theme.fontSize(17)
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }

        SearchFieldSurface {
            width: parent.width
            height: 52
            visible: !prompt.choosing
            theme: prompt.theme
            motion: prompt.motion
            fieldFocused: credential.activeFocus

            TextInput {
                id: credential
                anchors {
                    fill: parent
                    leftMargin: prompt.theme.spacing4
                    rightMargin: prompt.theme.spacing4
                }
                verticalAlignment: TextInput.AlignVCenter
                echoMode: prompt.request && prompt.request.kind === "secret" ? TextInput.Password : TextInput.Normal
                passwordCharacter: "●"
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
                color: prompt.theme.textStrong
                selectionColor: prompt.theme.selectionFill
                selectedTextColor: prompt.theme.textStrong
                font.family: prompt.runtime.fontSans
                font.pixelSize: prompt.theme.fontSize(16)
                maximumLength: 4096
                clip: true

                Keys.onPressed: event => {
                    // Printable keys belong to the credential field even when a
                    // palette action is remapped to a letter.
                    const editingKey = event.key >= Qt.Key_Space && event.key <= Qt.Key_AsciiTilde && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier));
                    if (editingKey)
                        return;
                    if (prompt.runtime.shellMatchesHint("CommandPalette.promptConfirm", event.key, event.modifiers)) {
                        if (!event.isAutoRepeat)
                            prompt.confirm();
                        event.accepted = true;
                    } else if (prompt.runtime.shellMatchesHint("CommandPalette.promptCancel", event.key, event.modifiers)) {
                        if (!event.isAutoRepeat)
                            prompt.cancel();
                        event.accepted = true;
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: prompt.theme.spacing2
            visible: prompt.choosing

            Repeater {
                model: prompt.choices
                delegate: ShellAction {
                    required property var modelData
                    required property int index
                    width: parent.width
                    height: Math.max(40, prompt.theme.minActionTarget)
                    runtime: prompt.runtime
                    theme: prompt.theme
                    motion: prompt.motion
                    title: modelData.label
                    shortcut: index < 9 ? prompt.runtime.shellKeyLabel("palette", String(index + 1)) : ""
                    compact: true
                    horizontalCompact: true
                    active: prompt.selectedIndex === index
                    onActivated: prompt.submit(modelData.value)
                }
            }
        }

        KeyHintStrip {
            width: parent.width
            visible: prompt.choosing
            runtime: prompt.runtime
            theme: prompt.theme
            hints: [
                {
                    shortcut: prompt.navigationHint,
                    label: "Select"
                }
            ]
        }

        Row {
            width: parent.width
            spacing: prompt.theme.spacing3
            ShellAction {
                width: Math.max(1, (parent.width - parent.spacing) / (prompt.choosing ? 1 : 2))
                height: Math.max(44, prompt.theme.minActionTarget)
                runtime: prompt.runtime
                theme: prompt.theme
                motion: prompt.motion
                title: "Cancel"
                actionId: "CommandPalette.promptCancel"
                compact: true
                horizontalCompact: true
                onActivated: prompt.cancel()
            }
            ShellAction {
                visible: !prompt.choosing
                width: Math.max(1, (parent.width - parent.spacing) / 2)
                height: Math.max(44, prompt.theme.minActionTarget)
                runtime: prompt.runtime
                theme: prompt.theme
                motion: prompt.motion
                title: "Continue"
                actionId: "CommandPalette.promptConfirm"
                compact: true
                horizontalCompact: true
                enabled: credential.text.length > 0
                onActivated: prompt.confirm()
            }
        }
    }
}
