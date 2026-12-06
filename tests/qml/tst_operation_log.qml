pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml/OperationLog.js" as OperationLog

TestCase {
    name: "OperationLog"

    function test_normalizationWithinQmlRuntime(): void {
        const entries = OperationLog.lines("Build\rCompile\u001b[32m\nApply");
        compare(entries.length, 3);
        compare(entries[0], "Build");
        compare(entries[1], "Compile");
        compare(entries[2], "Apply");
    }
}
