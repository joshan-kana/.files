pragma ComponentBehavior: Bound
import QtQuick

ShellSurface {
    id: card
    required property RuntimeConfig runtime
    required property string title
    required property string action
    property string description: ""
    property string unit: ""
    property string adjustShortcut: ""
    property real value: 0
    property real minimum: 0
    property real maximum: 100
    property real step: 1
    property bool valueAvailable: false
    property bool supported: true
    property bool busy: false
    property bool dragging: false
    property bool liveUpdates: false
    property bool selectedParameter: false
    property bool queueKeyboardUpdates: false
    property real keyboardTarget: NaN
    readonly property real displayValue: Number.isFinite(keyboardTarget) ? keyboardTarget : value
    onValueChanged: if (Number.isFinite(keyboardTarget) && value === keyboardTarget)
        keyboardTarget = NaN
    property real stagedValue: 0
    readonly property bool editing: exactValue.editing
    readonly property string formattedValue: valueAvailable ? Number(displayValue.toFixed(2)) + (unit ? (unit === "×" ? unit : " " + unit) : "") : "Unavailable"
    signal valueCommitted(real next)
    signal editEnded
    signal selectedRequested
    onEditingChanged: if (editing)
        selectedRequested()

    implicitHeight: content.implicitHeight + theme.spacing3 * 2
    surfaceLayer: ShellSurface.Control
    cornerRadius: theme.radiusMedium
    outlined: selectedParameter
    borderWidth: outlined ? theme.borderFocus : 0
    borderColor: outlined ? theme.focusColor : "transparent"
    fillColor: theme.expressiveSurfaceStrong

    HoverHandler {
        id: cardHover
    }
    StateLayer {
        theme: card.theme
        motion: card.motion
        selected: card.selectedParameter
        manualHover: cardHover.hovered
        effectScaleX: 1
        effectScaleY: 1
        cornerRadius: card.cornerRadius
        Accessible.role: Accessible.Button
        Accessible.name: "Select " + card.title
        Accessible.onPressAction: card.selectedRequested()
        onActivated: card.selectedRequested()
    }

    function quantize(next: real): real {
        return Number(Math.max(minimum, Math.min(maximum, minimum + Math.round((next - minimum) / step) * step)).toFixed(2));
    }
    function beginEdit(): void {
        exactValue.beginEdit();
    }
    function adjust(delta: real): void {
        if (!valueAvailable || !supported || busy && !queueKeyboardUpdates)
            return;
        const current = queueKeyboardUpdates && Number.isFinite(keyboardTarget) ? keyboardTarget : value;
        const next = quantize(current + delta);
        if (next === current)
            return;
        parameterSlider.beginKeyboardAdjustment();
        if (queueKeyboardUpdates)
            keyboardTarget = next;
        valueCommitted(next);
    }
    function cancel(): bool {
        return exactValue.cancel();
    }

    Column {
        id: content
        anchors {
            left: parent.left
            right: parent.right
            verticalCenter: parent.verticalCenter
            margins: card.theme.spacing3
        }
        spacing: card.theme.spacing2

        Flow {
            id: header
            width: parent.width
            height: childrenRect.height
            spacing: card.theme.spacing2
            readonly property real controlsWidth: Math.min(width, valueControls.naturalWidth)
            // Measure the actual title/readback in their rendered fonts.
            // A long description may wrap, but the value editor stays whole.
            readonly property real minCopyWidth: Math.max(card.theme.fontSize(135), Math.min(card.theme.fontSize(260), Math.max(titleMeasure.advanceWidth, descriptionMeasure.advanceWidth) + card.theme.spacing3 * 2))
            readonly property bool sameLine: width >= minCopyWidth + controlsWidth + spacing
            TextMetrics {
                id: titleMeasure
                text: card.title
                font.family: card.runtime.fontSans
                font.pixelSize: card.theme.fontAction
            }
            TextMetrics {
                id: descriptionMeasure
                text: card.description
                font.family: card.runtime.fontSans
                font.pixelSize: card.theme.fontSupporting
            }
            Column {
                id: copy
                width: header.sameLine ? Math.max(1, header.width - header.controlsWidth - header.spacing) : header.width
                spacing: card.theme.spacing1
                ShellText {
                    width: parent.width
                    runtime: card.runtime
                    theme: card.theme
                    text: card.title
                    textRole: ShellText.Action
                    wrapMode: Text.WordWrap
                }
                ShellText {
                    visible: card.description.length > 0
                    width: parent.width
                    runtime: card.runtime
                    theme: card.theme
                    text: card.description
                    textRole: ShellText.Supporting
                    wrapMode: Text.WordWrap
                }
            }
            Flow {
                width: header.sameLine ? header.controlsWidth : header.width
                height: childrenRect.height
                spacing: header.spacing
                Row {
                    id: valueControls
                    readonly property real naturalWidth: (adjustHint.visible ? adjustHint.implicitWidth + spacing : 0) + Math.max(card.theme.fontSize(85), exactValue.preferredWidth)
                    width: Math.min(parent.width, naturalWidth)
                    height: Math.max(card.theme.minActionTarget, exactValue.implicitHeight, adjustHint.implicitHeight)
                    spacing: header.spacing
                    KeyHint {
                        id: adjustHint
                        anchors.verticalCenter: parent.verticalCenter
                        visible: card.adjustShortcut.length > 0
                        width: visible ? implicitWidth : 0
                        runtime: card.runtime
                        theme: card.theme
                        shortcut: card.adjustShortcut
                        compact: true
                    }
                    ShellNumericInput {
                        id: exactValue
                        width: Math.max(1, Math.min(Math.max(card.theme.fontSize(85), preferredWidth), valueControls.width - adjustHint.width - (adjustHint.visible ? valueControls.spacing : 0)))
                        anchors.verticalCenter: parent.verticalCenter
                        runtime: card.runtime
                        theme: card.theme
                        motion: card.motion
                        title: card.title
                        value: card.value
                        minimum: card.minimum
                        maximum: card.maximum
                        wholeNumber: card.step === 1
                        unit: card.unit
                        inlineReadback: true
                        inlineMinimumHeight: card.theme.minActionTarget
                        readbackText: card.formattedValue
                        editShortcut: card.runtime.shellHint(card.action)
                        enabled: card.valueAvailable && card.supported && !card.busy
                        onValueCommitted: next => {
                            if (next !== card.value)
                                card.valueCommitted(card.step === 1 ? Math.round(next) : Number(next.toFixed(2)));
                        }
                        onEditEnded: card.editEnded()
                    }
                }
            }
        }

        ShellSlider {
            id: parameterSlider
            width: parent.width
            height: Math.max(32, implicitHeight)
            theme: card.theme
            motion: card.motion
            from: card.minimum
            to: card.maximum
            value: card.dragging ? card.stagedValue : card.displayValue
            enabled: card.valueAvailable && card.supported && (!card.busy || card.queueKeyboardUpdates)
            density: ShellSlider.Standard
            wheelStep: card.step
            Accessible.role: Accessible.Slider
            Accessible.name: card.title + ", " + card.formattedValue
            Accessible.description: card.description
            onInteractionStarted: next => {
                card.selectedRequested();
                card.keyboardTarget = NaN;
                card.dragging = true;
                card.stagedValue = card.quantize(next);
                if (card.liveUpdates && card.stagedValue !== card.value)
                    card.valueCommitted(card.stagedValue);
            }
            onInteractionUpdated: next => {
                const staged = card.quantize(next);
                if (staged !== card.stagedValue) {
                    card.stagedValue = staged;
                    if (card.liveUpdates)
                        card.valueCommitted(staged);
                }
            }
            onInteractionFinished: next => {
                const selected = card.quantize(next);
                const staged = card.stagedValue;
                card.dragging = false;
                if (card.valueAvailable && (selected !== card.value || card.liveUpdates && selected !== staged))
                    card.valueCommitted(selected);
            }
            onInteractionCanceled: card.dragging = false
        }
    }
}
