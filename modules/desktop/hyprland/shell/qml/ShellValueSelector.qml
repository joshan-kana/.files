pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

// A single-choice field with an in-panel menu. The caller owns navigation
// scope and the actual value; the list has no independent settings state.
Column {
    id: selector
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property string title
    required property string shortcut
    required property string confirmShortcut
    property var options: []
    property var disabledIndices: []
    property bool highlighted: false
    property bool showField: true
    property bool exactEditable: false
    property string editShortcut: ""
    property string exactText: options[selectedIndex] || ""
    property string editText: exactText
    property var validateExact: null
    property string exactError: ""
    property bool exactEditing: false
    readonly property bool editing: exactEditing || exactInput.activeFocus
    signal exactCommitted(string value)
    signal editEnded
    readonly property bool canChoose: options.some((value, index) => index !== selectedIndex && !disabledIndices.includes(index))
    onCanChooseChanged: if (!canChoose)
        cancel()

    onOptionsChanged: {
        if (!canChoose)
            cancel();
        else
            highlightedIndex = Math.max(0, Math.min(options.length - 1, highlightedIndex));
    }
    property int selectedIndex: -1
    property int highlightedIndex: 0
    property bool expanded: false
    signal chosen(int index)
    signal opened

    spacing: theme.spacing1

    function toggle(): void {
        if (canChoose && enabled)
            (exactEditable ? presetAction : field).trigger();
    }
    function beginExactEdit(): void {
        if (!exactEditable || !enabled)
            return;
        expanded = false;
        exactError = "";
        exactEditing = true;
        exactInput.text = editText;
        Qt.callLater(() => {
            if (selector.exactEditing) {
                exactInput.forceActiveFocus();
                exactInput.selectAll();
            }
        });
    }
    function cancelExact(): bool {
        if (!editing)
            return false;
        exactEditing = false;
        exactError = "";
        exactInput.text = editText;
        exactInput.focus = false;
        editEnded();
        return true;
    }
    function commitExact(): bool {
        if (!exactEditing)
            return false;
        const parsed = validateExact ? validateExact(exactInput.text) : {
            valid: !!exactInput.text.trim(),
            value: exactInput.text.trim(),
            reason: "Enter a value"
        };
        if (!parsed.valid) {
            exactError = parsed.reason || "Invalid value";
            return false;
        }
        exactEditing = false;
        exactError = "";
        exactCommitted(String(parsed.value));
        exactInput.focus = false;
        editEnded();
        return true;
    }
    function cancel(): bool {
        if (editing)
            return cancelExact();
        if (!expanded)
            return false;
        expanded = false;
        return true;
    }
    onEnabledChanged: if (!enabled)
        cancel()
    function moveHighlight(delta: int): void {
        let next = highlightedIndex + delta;
        while (next >= 0 && next < options.length && disabledIndices.includes(next))
            next += delta;
        if (next >= 0 && next < options.length)
            highlightedIndex = next;
    }
    function commit(): void {
        if (!expanded)
            return;
        (menuRows.itemAt(highlightedIndex) as ShellAction)?.trigger();
    }
    onHighlightedIndexChanged: {
        const row = menuRows.itemAt(highlightedIndex);
        if (expanded && row) {
            if (row.y < menuScroll.contentY)
                menuScroll.contentY = row.y;
            else if (row.y + row.height > menuScroll.contentY + menuScroll.height)
                menuScroll.contentY = Math.max(0, row.y + row.height - menuScroll.height);
        }
    }

    ShellText {
        width: parent.width
        runtime: selector.runtime
        theme: selector.theme
        text: selector.title
        textRole: ShellText.Supporting
    }
    ShellSurface {
        visible: selector.showField && !selector.canChoose && !selector.exactEditable
        width: parent.width
        height: visible ? Math.max(selector.theme.fontSize(44), singleValue.implicitHeight + selector.theme.spacing2 * 2) : 0
        theme: selector.theme
        motion: selector.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: selector.theme.radiusMedium
        ShellText {
            id: singleValue
            width: Math.max(1, parent.width - selector.theme.spacing3 * 2)
            anchors.centerIn: parent
            runtime: selector.runtime
            theme: selector.theme
            text: selector.options[selector.selectedIndex] || "Unavailable"
            textRole: ShellText.Readback
            wrapMode: Text.WordWrap
        }
    }
    ShellAction {
        id: field
        visible: selector.showField && selector.canChoose && !selector.exactEditable
        width: parent.width
        height: Math.max(selector.theme.fontSize(44), implicitHeight)
        runtime: selector.runtime
        theme: selector.theme
        motion: selector.motion
        compact: true
        horizontalCompact: true
        restingRadius: selector.theme.radiusMedium
        icon: DesktopIcons.actionGlyph(selector.expanded ? "collapse" : "expand")
        title: selector.options[selector.selectedIndex] || "Unavailable"
        shortcut: selector.expanded ? "" : selector.shortcut
        active: selector.expanded
        highlighted: selector.highlighted && !selector.expanded
        actionFill: active ? selector.theme.choiceFill(activeColor) : selector.theme.expressiveSurfaceStrong
        actionForeground: active ? selector.theme.choiceForeground(activeColor) : selector.theme.readableColor(activeColor, actionFill)
        activeColor: selector.theme.choiceColor
        enabled: selector.canChoose
        Accessible.description: selector.title
        onActivated: {
            selector.expanded = !selector.expanded;
            if (selector.expanded) {
                selector.opened();
                selector.highlightedIndex = Math.max(0, selector.selectedIndex >= 0 ? selector.selectedIndex : selector.options.findIndex((value, index) => !selector.disabledIndices.includes(index)));
                Qt.callLater(() => {
                    const row = menuRows.itemAt(selector.highlightedIndex);
                    if (row)
                        menuScroll.contentY = Math.max(0, Math.min(row.y, menuScroll.contentHeight - menuScroll.height));
                });
            }
        }
    }
    // The current value owns exact text entry. Its independent right-hand
    // action owns preset selection and keeps the canonical shortcut keycap.
    Row {
        visible: selector.showField && selector.exactEditable
        width: parent.width
        height: visible ? Math.max(selector.theme.minActionTarget, presetAction.implicitHeight) : 0
        spacing: selector.theme.spacing1

        ShellSurface {
            id: exactSurface
            width: Math.max(1, parent.width - presetAction.width - (presetAction.visible ? parent.spacing : 0))
            height: parent.height
            theme: selector.theme
            motion: selector.motion
            surfaceLayer: ShellSurface.Control
            cornerRadius: selector.theme.radiusMedium
            fillColor: selector.theme.expressiveSurfaceStrong
            outlined: exactInput.activeFocus || selector.exactError.length > 0
            borderWidth: outlined ? selector.theme.borderFocus : 0
            borderColor: selector.exactError.length > 0 ? selector.theme.warning : selector.theme.focusColor
            activeFocusOnTab: selector.enabled
            Accessible.role: Accessible.Button
            Accessible.name: "Edit " + selector.title + ", " + selector.exactText
            Accessible.onPressAction: selector.beginExactEdit()
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                    if (!event.isAutoRepeat)
                        selector.beginExactEdit();
                    event.accepted = true;
                }
            }
            ShellText {
                visible: !selector.exactEditing
                anchors {
                    fill: parent
                    leftMargin: selector.theme.spacing3
                    rightMargin: selector.theme.spacing3 + (editHint.visible ? editHint.implicitWidth + selector.theme.spacing1 : 0)
                }
                verticalAlignment: Text.AlignVCenter
                runtime: selector.runtime
                theme: selector.theme
                text: selector.exactText
                textRole: ShellText.Readback
                elide: Text.ElideRight
            }
            KeyHint {
                id: editHint
                visible: selector.editShortcut.length > 0 && !selector.exactEditing
                anchors.right: parent.right
                anchors.rightMargin: selector.theme.spacing2
                anchors.verticalCenter: parent.verticalCenter
                runtime: selector.runtime
                theme: selector.theme
                shortcut: selector.editShortcut
                compact: true
                available: selector.enabled
            }
            TextInput {
                id: exactInput
                visible: selector.exactEditing
                anchors {
                    fill: parent
                    leftMargin: selector.theme.spacing3
                    rightMargin: selector.theme.spacing3
                }
                color: selector.theme.textStrong
                selectedTextColor: selector.theme.onColor(selector.theme.selectionFill)
                selectionColor: selector.theme.selectionFill
                font.family: selector.runtime.fontMono
                font.pixelSize: selector.theme.fontSize(12)
                verticalAlignment: TextInput.AlignVCenter
                enabled: selector.enabled
                activeFocusOnTab: true
                selectByMouse: true
                Accessible.role: Accessible.EditableText
                Accessible.name: "Exact " + selector.title
                onActiveFocusChanged: if (!activeFocus && selector.exactEditing)
                    selector.cancelExact()
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (!event.isAutoRepeat)
                            selector.commitExact();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        if (!event.isAutoRepeat)
                            selector.cancelExact();
                        event.accepted = true;
                    } else if (event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab) {
                        event.accepted = true;
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                enabled: selector.enabled && !selector.exactEditing
                hoverEnabled: true
                cursorShape: Qt.IBeamCursor
                onClicked: selector.beginExactEdit()
            }
        }
        ShellAction {
            id: presetAction
            visible: selector.canChoose
            width: visible ? implicitWidth : 0
            height: parent.height
            runtime: selector.runtime
            theme: selector.theme
            motion: selector.motion
            compact: true
            iconOnly: true
            inlineIconHint: true
            icon: DesktopIcons.actionGlyph(selector.expanded ? "collapse" : "expand")
            title: "Choose " + selector.title.toLowerCase() + " preset"
            shortcut: selector.shortcut
            enabled: selector.canChoose && !selector.exactEditing
            active: selector.expanded
            onActivated: {
                selector.expanded = !selector.expanded;
                if (selector.expanded) {
                    selector.opened();
                    selector.highlightedIndex = Math.max(0, selector.selectedIndex >= 0 ? selector.selectedIndex : selector.options.findIndex((_, index) => !selector.disabledIndices.includes(index)));
                }
            }
        }
    }
    ShellText {
        visible: selector.exactError.length > 0
        width: parent.width
        runtime: selector.runtime
        theme: selector.theme
        text: selector.exactError
        color: selector.theme.warning
        textRole: ShellText.Supporting
        wrapMode: Text.WordWrap
    }
    ShellSurface {
        width: parent.width
        visible: selector.expanded
        height: visible ? Math.min(menuContent.implicitHeight + selector.theme.spacing2 * 2, selector.theme.fontSize(240)) : 0
        theme: selector.theme
        motion: selector.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: selector.theme.radiusMedium
        Flickable {
            id: menuScroll
            anchors.fill: parent
            anchors.margins: selector.theme.spacing2
            contentWidth: width
            contentHeight: menuContent.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: menuContent
                width: menuScroll.width
                spacing: selector.theme.spacing1
                Repeater {
                    id: menuRows
                    model: selector.expanded ? selector.options : []
                    delegate: ShellChoice {
                        required property int index
                        required property string modelData
                        width: menuContent.width
                        height: Math.max(selector.theme.fontSize(40), implicitHeight)
                        runtime: selector.runtime
                        theme: selector.theme
                        motion: selector.motion
                        compact: true
                        horizontalCompact: true
                        title: modelData
                        icon: index === selector.selectedIndex ? DesktopIcons.actionGlyph("confirm") : ""
                        joined: false
                        enabled: !selector.disabledIndices.includes(index)
                        active: index === selector.selectedIndex
                        highlighted: index === selector.highlightedIndex
                        activeColor: selector.theme.choiceColor
                        shortcut: highlighted ? selector.confirmShortcut : ""
                        onActivated: {
                            selector.expanded = false;
                            selector.chosen(index);
                        }
                    }
                }
            }
        }
    }
}
