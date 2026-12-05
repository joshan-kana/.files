import QtQuick

TextInput {
    id: editor

    signal commitRequested
    signal cancelRequested

    // The editor owns text input; application shortcuts must not steal it.
    Keys.onShortcutOverride: event => {
        const closeAll = event.key === Qt.Key_Escape && (event.modifiers & Qt.ShiftModifier);
        if (event.key !== Qt.Key_Tab && event.key !== Qt.Key_Backtab && !closeAll)
            event.accepted = true;
    }
    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (!event.isAutoRepeat)
                editor.commitRequested();
            event.accepted = true;
        } else if (event.key === Qt.Key_Escape) {
            if (!event.isAutoRepeat)
                editor.cancelRequested();
            event.accepted = true;
        }
    }
}
