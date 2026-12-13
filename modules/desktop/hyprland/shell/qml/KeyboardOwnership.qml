import QtQuick

QtObject {
    required property Item focusRoot
    readonly property var focusedItem: focusRoot && focusRoot.Window.window ? focusRoot.Window.window.activeFocusItem : null
    readonly property bool textEditorFocused: focusedItem instanceof TextInput || focusedItem instanceof TextEdit
    readonly property Item focusedDescendant: {
        if (!focusRoot || !focusedItem || focusedItem === focusRoot)
            return null;
        for (let item = focusedItem; item; item = item.parent) {
            if (item === focusRoot)
                return focusedItem;
        }
        return null;
    }

    function releaseNestedFocus(): bool {
        const item = focusedDescendant;
        if (!item)
            return false;
        item.focus = false;
        focusRoot.forceActiveFocus();
        return true;
    }
}
