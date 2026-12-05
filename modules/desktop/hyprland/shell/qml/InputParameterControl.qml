pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

// One compact native input parameter: immediate slider, exact entry, scoped inheritance.
Column {
    id: control
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property string title
    required property string action
    property string unit: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property real step: 1
    property bool valueAvailable: false
    property bool resetAvailable: false
    property bool busy: false
    property bool dragging: false
    property real stagedValue: 0
    readonly property bool editing: exactValue.editing
    readonly property string formattedValue: valueAvailable ? Number(value.toFixed(2)) + (unit ? " " + unit : "") : "Unavailable"
    signal valueCommitted(real next)
    signal resetRequested
    signal editEnded

    spacing: theme.spacing1
    function quantize(next: real): real {
        return Number(Math.max(minimum, Math.min(maximum, minimum + Math.round((next - minimum) / step) * step)).toFixed(2));
    }
    function beginEdit(): void {
        exactValue.beginEdit();
    }
    function cancel(): bool {
        return exactValue.cancel();
    }

    Row {
        width: parent.width
        spacing: control.theme.spacing1
        ShellText {
            id: label
            width: Math.max(1, parent.width - exactValue.width - resetAction.width - parent.spacing * 2)
            anchors.verticalCenter: parent.verticalCenter
            runtime: control.runtime
            theme: control.theme
            text: control.title
            textRole: ShellText.Action
            wrapMode: Text.WordWrap
        }
        ShellNumericInput {
            id: exactValue
            width: Math.max(control.theme.fontSize(85), preferredWidth)
            runtime: control.runtime
            theme: control.theme
            motion: control.motion
            title: control.title
            value: control.value
            minimum: control.minimum
            maximum: control.maximum
            wholeNumber: control.step === 1
            unit: control.unit
            inlineReadback: true
            inlineMinimumHeight: control.theme.fontSize(36)
            readbackText: control.formattedValue
            editShortcut: control.runtime.shellHint(control.action)
            enabled: control.valueAvailable && !control.busy
            onValueCommitted: next => control.valueCommitted(control.step === 1 ? Math.round(next) : Number(next.toFixed(2)))
            onEditEnded: control.editEnded()
        }
        ShellUtilityAction {
            id: resetAction
            anchors.verticalCenter: parent.verticalCenter
            runtime: control.runtime
            theme: control.theme
            motion: control.motion
            icon: DesktopIcons.actionGlyph("reset")
            title: "Restore " + control.title.toLowerCase() + " default"
            enabled: control.resetAvailable && !control.busy
            onActivated: control.resetRequested()
        }
    }

    ShellSlider {
        width: parent.width
        theme: control.theme
        motion: control.motion
        from: control.minimum
        to: control.maximum
        value: control.dragging ? control.stagedValue : control.value
        enabled: control.valueAvailable && !control.busy
        density: ShellSlider.Compact
        wheelStep: control.step
        Accessible.role: Accessible.Slider
        Accessible.name: control.title + ", " + control.formattedValue
        onInteractionStarted: next => {
            control.dragging = true;
            control.stagedValue = control.quantize(next);
        }
        onInteractionUpdated: next => control.stagedValue = control.quantize(next)
        onInteractionFinished: next => {
            control.dragging = false;
            const selected = control.quantize(next);
            if (control.valueAvailable && selected !== control.value)
                control.valueCommitted(selected);
        }
        onInteractionCanceled: control.dragging = false
    }
}
