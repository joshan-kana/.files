pragma ComponentBehavior: Bound
import QtQuick

// Independent quick action on the top-left of a tile with details.
// The remainder of the tile opens details without modifying backend state.
Item {
    id: action
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property string shortcut
    required property Item control
    readonly property bool visualPressed: interaction.visualPressed
    readonly property bool pointerHovered: interaction.pointerHovered
    property string actionName: "Toggle"
    property bool selected: false
    property bool switchControl: false
    property bool available: true
    property bool showWithoutShortcut: false
    property color emphasisColor: theme.toggleColor
    signal activated

    function trigger(): void {
        if (!available || !visible)
            return;
        interaction.trigger();
    }

    visible: shortcut.length > 0 || showWithoutShortcut
    readonly property point controlPosition: control.mapToItem(parent, 0, 0)
    width: control.width
    height: control.height
    x: controlPosition.x - (width - control.width) / 2
    y: controlPosition.y - (height - control.height) / 2

    StateLayer {
        id: interaction
        // Only the visible switch or cycle control receives pointer input.
        // Its shortcut hint stays outside this hit target.
        // Switches, cycle buttons and their keyboard triggers share the
        // same local hover/press feedback on the painted control.
        feedbackParent: action.control
        showHover: true
        theme: action.theme
        motion: action.motion
        cornerRadius: action.switchControl ? action.control.height / 2 : Math.min(11, action.control.height / 3)
        hoverOpacity: 0.09
        pressOpacity: 0.16
        stateColor: action.emphasisColor
        selected: action.selected
        keyboardFocusable: action.showWithoutShortcut && action.shortcut.length === 0
        disabled: !action.available
        Accessible.role: action.switchControl ? Accessible.CheckBox : Accessible.Button
        Accessible.checkable: action.switchControl
        Accessible.checked: action.switchControl && action.selected
        Accessible.name: action.available ? action.actionName : action.actionName + " unavailable"
        Accessible.onPressAction: action.trigger()
        onActivated: if (action.available)
            action.activated()
    }
}
