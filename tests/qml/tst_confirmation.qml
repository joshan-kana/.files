import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml" as Desktop

TestCase {
    name: "ConfirmationState"
    when: true

    Desktop.ConfirmationState {
        id: confirmation
    }

    SignalSpy {
        id: expiration
        target: confirmation
        signalName: "expired"
    }

    function init(): void {
        confirmation.cancel();
        confirmation.timeoutMs = 5000;
        expiration.clear();
    }

    function test_armsAndConfirmsOnlyTheSameAction(): void {
        compare(confirmation.request(""), false);
        compare(confirmation.pending, "");
        compare(confirmation.request("poweroff"), false);
        compare(confirmation.pending, "poweroff");
        compare(confirmation.request("restart"), false);
        compare(confirmation.pending, "restart");
        compare(confirmation.request("poweroff"), false);
        compare(confirmation.request("poweroff"), true);
        compare(confirmation.pending, "");
        compare(confirmation.request("poweroff"), false);
    }

    function test_cancelDisarms(): void {
        compare(confirmation.request("restart"), false);
        confirmation.cancel();
        compare(confirmation.pending, "");
        compare(confirmation.request("restart"), false);
    }

    function test_expirationDisarmsAndSignals(): void {
        confirmation.timeoutMs = 20;
        compare(confirmation.request("restart"), false);
        tryCompare(confirmation, "pending", "", 1000);
        compare(expiration.count, 1);
        compare(confirmation.request("restart"), false);
    }
}
