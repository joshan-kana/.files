import QtQuick
import QtQuick.Controls
import QtTest
import "../../modules/desktop/hyprland/shell/qml" as Desktop

TestCase {
    id: testCase
    name: "KeyboardOwnership"
    when: windowShown
    width: 380
    height: 360

    property int hubActivations: 0
    property int closeAllActivations: 0
    Desktop.KeyboardOwnership {
        id: ownership
        focusRoot: singleLine
    }
    readonly property bool textEditing: ownership.textEditorFocused
    readonly property bool hubNavigationEnabled: !textEditing
    readonly property bool hubHintVisible: hubNavigationEnabled

    Shortcut {
        sequence: "I"
        context: Qt.ApplicationShortcut
        enabled: testCase.hubNavigationEnabled
        onActivated: testCase.hubActivations++
    }
    Shortcut {
        sequence: "Shift+Escape"
        context: Qt.ApplicationShortcut
        onActivated: testCase.closeAllActivations++
    }

    TextInput {
        id: singleLine
        width: 200
        height: 36
    }
    TextEdit {
        id: multiLine
        y: 45
        width: 200
        height: 36
    }
    TextField {
        id: field
        y: 90
        width: 200
        height: 36
    }
    TextArea {
        id: area
        y: 135
        width: 200
        height: 36
    }
    Desktop.ExactTextInput {
        id: numericEditor
        y: 240
        width: 200
        height: 36
    }
    Rectangle {
        id: keySink
        y: 185
        width: 200
        height: 40
        focus: false
    }

    function init(): void {
        testCase.hubActivations = 0;
        testCase.closeAllActivations = 0;
        singleLine.text = "";
        multiLine.text = "";
        field.text = "";
        area.text = "";
        keySink.forceActiveFocus();
        tryCompare(testCase, "hubNavigationEnabled", true);
    }

    function test_textControlsOwnTheirKeystrokes(): void {
        for (const input of [singleLine, multiLine, field, area]) {
            verify(input instanceof TextInput || input instanceof TextEdit);
            input.forceActiveFocus();
            tryCompare(testCase, "textEditing", true);
            compare(testCase.hubHintVisible, false);
            keyClick(Qt.Key_I);
            compare(input.text, "i");
            compare(testCase.hubActivations, 0);
        }
        keySink.forceActiveFocus();
        tryCompare(testCase, "textEditing", false);
        compare(testCase.hubHintVisible, true);
        keyClick(Qt.Key_I);
        compare(testCase.hubActivations, 1);
    }

    function test_reservedCloseAll(): void {
        for (const input of [singleLine, multiLine, field, area, numericEditor]) {
            input.forceActiveFocus();
            tryCompare(testCase, "textEditing", true);
            keyClick(Qt.Key_Escape, Qt.ShiftModifier);
            compare(testCase.closeAllActivations, 1);
            testCase.closeAllActivations = 0;
        }
    }
}
