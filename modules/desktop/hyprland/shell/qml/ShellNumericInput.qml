pragma ComponentBehavior: Bound
import QtQuick
import "NumericValue.js" as NumericValue
import "DesktopIcons.js" as DesktopIcons

// Exact numeric entry that stages a value only after Enter or explicit confirmation.
// The surrounding setting owns persistence and enforcement; Escape discards edits.
Column {
    id: field
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property string title: "Value"
    property string unit: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property bool wholeNumber: true
    property bool timeOfDay: false
    property var validateText: null
    property string editText: timeOfDay ? readbackText : NumericValue.display(value, wholeNumber)
    property string editShortcut: ""
    property bool showEditHint: true
    property bool confirmable: false
    property string errorText: ""
    property bool editStarted: false
    property bool inlineReadback: false
    property bool inlineFilled: false
    property int inlineAlignment: Text.AlignHCenter
    property real inlineMinimumHeight: theme.fontSize(28)
    property bool inlineEditing: false
    property string readbackText: NumericValue.display(value, wholeNumber) + (unit ? " " + unit : "")
    readonly property bool editing: entry.activeFocus || inlineEditing
    readonly property real preferredWidth: Math.max(theme.fontSize(72), readbackStatic.implicitWidth + (hintSlot.visible ? hintSlot.width + theme.spacing1 : 0) + theme.spacing3 * 2, inlineEditing ? entry.contentWidth + (hintSlot.visible ? hintSlot.width + theme.spacing1 : 0) + theme.spacing3 * 2 : 0)
    readonly property real preferredLayoutWidth: preferredWidth
    signal valueCommitted(real next)
    signal textCommitted(string next)
    signal editEnded

    spacing: theme.spacing1

    function beginEdit(): void {
        if (!enabled)
            return;
        if (inlineReadback)
            inlineEditing = true;
        entry.text = editText;
        Qt.callLater(() => {
            if (!field.enabled)
                return;
            entry.forceActiveFocus();
            entry.selectAll();
        });
    }

    function cancel(): bool {
        if (!editStarted && !inlineEditing)
            return false;
        editStarted = false;
        errorText = "";
        entry.text = editText;
        inlineEditing = false;
        entry.focus = false;
        editEnded();
        return true;
    }

    function commit(): bool {
        const parsed = validateText ? validateText(entry.text) : timeOfDay ? NumericValue.parseClock(entry.text) : NumericValue.parse(entry.text, minimum, maximum, wholeNumber);
        if (!parsed.valid) {
            errorText = parsed.reason;
            return false;
        }
        editStarted = false;
        errorText = "";
        if (validateText)
            textCommitted(String(parsed.value));
        else
            valueCommitted(parsed.value);
        inlineEditing = false;
        entry.focus = false;
        editEnded();
        return true;
    }

    onEditTextChanged: if (!editStarted)
        entry.text = editText

    Component.onCompleted: entry.text = editText

    ShellText {
        visible: !field.inlineReadback && field.title.length > 0
        width: parent.width
        runtime: field.runtime
        theme: field.theme
        text: field.title
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }
    ShellSurface {
        id: valueSurface
        width: parent.width
        height: field.inlineReadback ? Math.max(field.inlineMinimumHeight, readbackStatic.implicitHeight + field.theme.spacing1 * 2, field.confirmable ? confirmAction.implicitHeight : 0) : Math.max(field.theme.minActionTarget, field.theme.fontSize(44))
        theme: field.theme
        motion: field.motion
        surfaceLayer: ShellSurface.Control
        cornerRadius: field.theme.radiusMedium
        fillColor: field.inlineReadback && !field.inlineFilled ? "transparent" : field.theme.expressiveSurfaceStrong
        outlined: entry.activeFocus || field.errorText.length > 0
        borderWidth: outlined ? field.theme.borderFocus : 0
        borderColor: field.errorText.length > 0 ? field.theme.warning : field.theme.focusColor
        activeFocusOnTab: field.inlineReadback && field.enabled
        Accessible.role: field.inlineReadback ? Accessible.Button : Accessible.EditableText
        Accessible.name: "Edit " + field.title + ", " + field.readbackText
        Accessible.onPressAction: field.beginEdit()
        Keys.onPressed: event => {
            if (field.inlineReadback && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)) {
                if (!event.isAutoRepeat)
                    field.beginEdit();
                event.accepted = true;
            }
        }
        Row {
            anchors {
                fill: parent
                leftMargin: field.theme.spacing3
                rightMargin: field.theme.spacing3
            }
            spacing: field.theme.spacing1
            ExactTextInput {
                id: entry
                visible: !field.inlineReadback || field.inlineEditing
                width: Math.max(1, parent.width - (unitLabel.visible ? unitLabel.width + parent.spacing : 0) - (hintSlot.visible ? hintSlot.width + parent.spacing : 0))
                anchors.verticalCenter: parent.verticalCenter
                color: field.theme.textStrong
                selectedTextColor: field.theme.onColor(field.theme.selectionFill)
                selectionColor: field.theme.selectionFill
                font.family: field.runtime.fontMono
                font.pixelSize: field.theme.fontSize(12)
                horizontalAlignment: field.inlineReadback ? field.inlineAlignment : TextInput.AlignRight
                selectByMouse: true
                activeFocusOnTab: true
                inputMethodHints: field.timeOfDay || field.validateText ? Qt.ImhNone : Qt.ImhFormattedNumbersOnly
                enabled: field.enabled
                Accessible.role: Accessible.EditableText
                Accessible.name: field.title + ", " + field.unit
                onActiveFocusChanged: {
                    if (activeFocus) {
                        field.editStarted = true;
                        field.errorText = "";
                        selectAll();
                    } else if (field.editStarted) {
                        // Let a pointer click on the adjacent Set action commit
                        // before treating focus loss as a canceled edit.
                        Qt.callLater(() => {
                            if (field.editStarted && !entry.activeFocus && !confirmAction.visualPressed)
                                field.cancel();
                        });
                    }
                }
                onCommitRequested: field.commit()
                onCancelRequested: field.cancel()
            }
            ShellText {
                id: readbackStatic
                visible: field.inlineReadback && !field.inlineEditing
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(1, parent.width - (hintSlot.visible ? hintSlot.width + parent.spacing : 0))
                runtime: field.runtime
                theme: field.theme
                text: field.readbackText
                textRole: ShellText.Readback
                color: field.enabled ? field.theme.valueColor : field.theme.textMuted
                horizontalAlignment: field.inlineAlignment
                wrapMode: Text.WordWrap
                font.underline: readbackArea.containsMouse
                Accessible.role: Accessible.Button
                Accessible.name: "Edit " + field.title + ", current " + field.readbackText
                Accessible.onPressAction: field.beginEdit()
            }
            Item {
                id: hintSlot
                // Derive availability from editing state, not child visibility:
                // a hidden parent also makes its children invisible.
                visible: field.inlineEditing ? field.confirmable : field.showEditHint && field.editShortcut.length > 0
                width: visible ? (field.inlineEditing ? confirmAction.implicitWidth : editHint.implicitWidth) : 0
                height: parent.height
                KeyHint {
                    id: editHint
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: field.editShortcut.length > 0 && field.showEditHint && !field.inlineEditing
                    runtime: field.runtime
                    theme: field.theme
                    shortcut: field.editShortcut
                    compact: true
                }
                ShellUtilityAction {
                    id: confirmAction
                    anchors.centerIn: parent
                    visible: field.confirmable && field.inlineEditing
                    runtime: field.runtime
                    theme: field.theme
                    motion: field.motion
                    icon: DesktopIcons.actionGlyph("confirm")
                    // The inline confirmation belongs inside the value field.
                    // Keep it a compact icon action in either Labels mode.
                    title: ""
                    Accessible.name: "Set " + field.title.toLowerCase()
                    onActivated: field.commit()
                }
            }
            ShellText {
                id: unitLabel
                visible: field.unit.length > 0 && (!field.inlineReadback || field.inlineEditing)
                anchors.verticalCenter: parent.verticalCenter
                runtime: field.runtime
                theme: field.theme
                text: field.unit
                textRole: ShellText.Utility
            }
        }
        MouseArea {
            id: readbackArea
            anchors.fill: parent
            enabled: field.inlineReadback && !field.inlineEditing && field.enabled
            hoverEnabled: true
            cursorShape: Qt.IBeamCursor
            onClicked: field.beginEdit()
        }
    }
    ShellText {
        visible: field.errorText.length > 0
        width: parent.width
        runtime: field.runtime
        theme: field.theme
        text: field.errorText
        color: field.theme.warning
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }
}
