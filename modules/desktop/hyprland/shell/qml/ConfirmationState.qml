import QtQuick

QtObject {
    id: guard

    property string pending: ""
    property int timeoutMs: 5000
    signal expired

    property Timer expiry: Timer {
        interval: guard.timeoutMs
        repeat: false
        onTriggered: {
            guard.cancel();
            guard.expired();
        }
    }

    function request(action: string): void {
        if (!action)
            return;
        pending = action;
        expiry.restart();
    }

    function confirm(action: string): bool {
        if (!action || pending !== action)
            return false;
        cancel();
        return true;
    }

    function cancel(): void {
        expiry.stop();
        pending = "";
    }
}
