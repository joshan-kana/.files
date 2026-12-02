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

    function test_onlyExplicitConfirmationCommits(): void {
        confirmation.request("");
        compare(confirmation.pending, "");
        confirmation.request("poweroff");
        compare(confirmation.pending, "poweroff");
        confirmation.request("poweroff");
        compare(confirmation.pending, "poweroff");
        compare(confirmation.confirm("restart"), false);
        compare(confirmation.pending, "poweroff");
        compare(confirmation.confirm(""), false);
        compare(confirmation.pending, "poweroff");
        compare(confirmation.confirm("poweroff"), true);
        compare(confirmation.pending, "");
        compare(confirmation.confirm("poweroff"), false);
    }

    function test_newActionReplacesPendingConfirmation(): void {
        confirmation.request("poweroff");
        confirmation.request("restart");
        compare(confirmation.pending, "restart");
        compare(confirmation.confirm("poweroff"), false);
        compare(confirmation.confirm("restart"), true);
    }

    function test_cancelDisarms(): void {
        confirmation.request("restart");
        confirmation.cancel();
        compare(confirmation.pending, "");
        compare(confirmation.confirm("restart"), false);
    }

    function test_expirationDisarmsAndSignals(): void {
        confirmation.timeoutMs = 20;
        confirmation.request("restart");
        tryCompare(confirmation, "pending", "", 1000);
        compare(expiration.count, 1);
        compare(confirmation.confirm("restart"), false);
    }
}
