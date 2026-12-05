import QtQuick

QtObject {
    required property Item focusRoot
    readonly property var focusedItem: focusRoot.Window.window ? focusRoot.Window.window.activeFocusItem : null
    readonly property bool textEditorFocused: focusedItem instanceof TextInput || focusedItem instanceof TextEdit
}
