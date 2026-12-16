import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

QtObject {
    id: router
    required property RuntimeConfig runtime

    // The existing display adapter is the only writer of monitor rules.
    // Actual topology changes or startup trigger one bounded recheck; no
    // polling service, second monitor manager or host-specific profile.
    property Process automaticProfile: Process {
        id: autoProfile
    }
    property Timer autoProfileDebounce: Timer {
        id: autoDebounce
        interval: 900
        onTriggered: {
            if (!autoProfile.running && router.runtime.displayControl.length > 0)
                autoProfile.exec([router.runtime.displayControl, "auto"]);
        }
    }
    Component.onCompleted: autoDebounce.restart()

    // The IPC fullscreen event is push-driven, but Quickshell does not update
    // toplevel.lastIpcObject until an explicit refresh. Resynchronise only on
    // that event so every shell surface sees the same authoritative state.
    property Connections fullscreenEvents: Connections {
        target: Hyprland
        function onRawEvent(event): void {
            if (event.name === "fullscreen" || event.name === "fullscreenv2")
                Hyprland.refreshToplevels();
            if (["monitoradded", "monitoraddedv2", "monitorremoved", "monitorremovedv2"].includes(event.name))
                autoDebounce.restart();
        }
    }

    readonly property var focusedScreen: {
        const focusedMonitor = Hyprland.focusedMonitor;

        if (focusedMonitor) {
            for (const screen of Quickshell.screens) {
                if (Hyprland.monitorFor(screen) === focusedMonitor)
                    return screen;
            }
        }

        for (const screen of Quickshell.screens) {
            const monitor = Hyprland.monitorFor(screen);
            if (monitor && monitor.focused)
                return screen;
        }

        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }
}
