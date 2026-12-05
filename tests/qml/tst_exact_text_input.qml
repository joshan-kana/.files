import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml" as Desktop

TestCase {
    name: "ExactTextInput"
    when: windowShown
    width: 300
    height: 100

    Desktop.ExactTextInput {
        id: editor
        width: 180
        height: 36
    }
    SignalSpy {
        id: commitSpy
        target: editor
        signalName: "commitRequested"
    }
    SignalSpy {
        id: cancelSpy
        target: editor
        signalName: "cancelRequested"
    }
    function test_typingAndConfirmation() {
        editor.text = "200";
        editor.forceActiveFocus();
        editor.selectAll();
        keyClick(Qt.Key_1);
        keyClick(Qt.Key_6);
        keyClick(Qt.Key_0);
        compare(editor.text, "160");
        keyClick(Qt.Key_Backspace);
        keyClick(Qt.Key_Period);
        keyClick(Qt.Key_5);
        compare(editor.text, "16.5");
        keyClick(Qt.Key_Return);
        compare(commitSpy.count, 1);
        keyClick(Qt.Key_Escape);
        compare(cancelSpy.count, 1);
    }
}
