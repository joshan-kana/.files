pragma ComponentBehavior: Bound
import QtQuick
import "NumericValue.js" as NumericValue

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
    property string errorText: ""
    property bool editStarted: false
    readonly property bool editing: entry.activeFocus
    signal valueCommitted(real next)
    signal editEnded

    spacing: theme.spacing1

    function beginEdit(): void {
        if (!enabled)
            return;
        entry.forceActiveFocus();
        entry.selectAll();
    }

    function cancel(): bool {
        if (!editStarted)
            return false;
        editStarted = false;
        errorText = "";
        entry.text = NumericValue.display(value, wholeNumber);
        entry.focus = false;
        editEnded();
        return true;
    }

    function commit(): bool {
        const parsed = NumericValue.parse(entry.text, minimum, maximum, wholeNumber);
        if (!parsed.valid) {
            errorText = parsed.reason;
            return false;
        }
        editStarted = false;
        errorText = "";
        valueCommitted(parsed.value);
        entry.focus = false;
        editEnded();
        return true;
    }

    onValueChanged: if (!editStarted)
        entry.text = NumericValue.display(value, wholeNumber)

    Component.onCompleted: entry.text = NumericValue.display(value, wholeNumber)

    ShellText {
        width: parent.width
        runtime: field.runtime
        theme: field.theme
        text: field.title
        textRole: ShellText.Supporting
    }
    ShellSurface {
        id: valueSurface
        width: parent.width
        height: Math.max(field.theme.minActionTarget, field.theme.fontSize(44))
        theme: field.theme
        motion: field.motion
        surfaceLayer: ShellSurface.Control
        cornerRadius: field.theme.radiusMedium
        fillColor: field.theme.expressiveSurfaceStrong
        outlined: entry.activeFocus || field.errorText.length > 0
        borderWidth: outlined ? field.theme.borderFocus : 0
        borderColor: field.errorText.length > 0 ? field.theme.warning : field.theme.focusColor
        Row {
            anchors {
                fill: parent
                leftMargin: field.theme.spacing3
                rightMargin: field.theme.spacing3
            }
            spacing: field.theme.spacing1
            TextInput {
                id: entry
                width: Math.max(1, parent.width - unitLabel.width - (unitLabel.visible ? parent.spacing : 0))
                anchors.verticalCenter: parent.verticalCenter
                color: field.theme.textStrong
                selectedTextColor: field.theme.onColor(field.theme.selectionFill)
                selectionColor: field.theme.selectionFill
                font.family: field.runtime.fontMono
                font.pixelSize: field.theme.fontSize(12)
                horizontalAlignment: TextInput.AlignRight
                selectByMouse: true
                activeFocusOnTab: true
                inputMethodHints: Qt.ImhFormattedNumbersOnly
                enabled: field.enabled
                Accessible.role: Accessible.EditableText
                Accessible.name: field.title + ", " + field.unit
                onActiveFocusChanged: {
                    if (activeFocus) {
                        field.editStarted = true;
                        field.errorText = "";
                        selectAll();
                    } else if (field.editStarted) {
                        field.cancel();
                    }
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (!event.isAutoRepeat)
                            field.commit();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (!event.isAutoRepeat)
                            field.cancel();
                        event.accepted = true;
                    }
                }
            }
            ShellText {
                id: unitLabel
                visible: field.unit.length > 0
                anchors.verticalCenter: parent.verticalCenter
                runtime: field.runtime
                theme: field.theme
                text: field.unit
                textRole: ShellText.Utility
            }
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
