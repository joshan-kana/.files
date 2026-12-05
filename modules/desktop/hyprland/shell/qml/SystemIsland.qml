pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: island

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property SystemState system
    required property PowerProfileState powerProfile
    property bool compact: false
    property bool frameConnected: false
    readonly property bool frameHover: statusPress.pointerHovered
    readonly property bool framePressed: statusPress.visualPressed

    signal activated
    signal inspectRequested
    signal trayMenuRequested(int index)

    implicitWidth: statusRow.implicitWidth + theme.spacing4 * 2
    implicitHeight: theme.barIslandHeight

    ShellSurface {
        anchors.fill: parent
        reactiveSurface: true
        frameConnected: island.frameConnected
        theme: island.theme
        motion: island.motion
        surfaceLayer: ShellSurface.Pane
        cornerRadius: theme.radiusIsland
        exponent: Math.min(4, theme.squircleExponent)
        elevated: false
        outlined: false
        fillColor: theme.background

        Row {
            id: statusRow
            z: 1
            anchors {
                left: parent.left
                leftMargin: island.theme.spacing4
                verticalCenter: parent.verticalCenter
            }
            height: island.theme.barIslandHeight
            spacing: island.compact ? island.theme.spacing1 : island.theme.spacing3

            // Contextual statuses belong to this single background surface.
            Text {
                visible: !island.compact && island.system.idleInhibited
                anchors.verticalCenter: parent.verticalCenter
                text: "󰅶"
                color: island.theme.positive
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(20)
            }

            Text {
                visible: island.system.screenSharing
                anchors.verticalCenter: parent.verticalCenter
                text: "󰍹"
                color: island.theme.critical
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(18)
                Accessible.role: Accessible.StaticText
                Accessible.name: island.system.screenShareDescription
            }

            Text {
                visible: island.system.activeCaptureStreams.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "󰍬"
                color: island.theme.warning
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(18)
                Accessible.role: Accessible.StaticText
                Accessible.name: "Microphone capture: " + island.system.captureDescription
            }

            Text {
                visible: island.system.activeCameraNodes.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "󰄀"
                color: island.theme.critical
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(18)
                Accessible.role: Accessible.StaticText
                Accessible.name: "Camera: " + island.system.cameraDescription
            }

            Text {
                visible: !island.compact && island.system.microphoneMuted
                anchors.verticalCenter: parent.verticalCenter
                text: "󰍭"
                color: island.theme.warning
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(16)
            }

            ResourceGauge {
                id: volumeStatus
                compactRingTuning: true
                visible: !island.compact
                width: 38
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                theme: island.theme
                motion: island.motion
                compact: true
                value: island.system.volume
                accentColor: island.theme.audioLevelColor(island.system.muted)
                compactIconSize: 20
                compactIcon: island.system.muted ? "󰖁" : island.system.volumePercent < 35 ? "󰕿" : "󰕾"
            }

            Text {
                width: 38
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: island.system.networkConnected ? (island.system.wifiConnected ? "󰤨" : "󰈀") : "󰖪"
                color: island.system.networkConnected ? island.theme.roleColor("connectivity") : island.theme.critical
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(24)
            }

            Row {
                visible: !island.compact && island.system.bluetoothAvailable
                anchors.verticalCenter: parent.verticalCenter
                spacing: island.theme.spacing1

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: island.system.bluetoothEnabled ? "󰂯" : "󰂲"
                    color: island.system.bluetoothConnectedCount > 0 ? island.theme.roleColor("connectivity") : island.theme.textMuted
                    font.family: "Symbols Nerd Font"
                    font.pixelSize: island.theme.fontSize(15)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: island.system.bluetoothConnectedCount > 0
                    text: island.system.bluetoothConnectedCount
                    color: island.theme.textStrong
                    font.family: island.runtime.fontMono
                    font.pixelSize: island.theme.fontSize(10)
                }
            }

            ResourceGauge {
                visible: !island.compact && (island.system.batteryAvailable || island.system.lowestPeripheralBattery !== null)
                width: 38
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                theme: island.theme
                motion: island.motion
                compact: true
                value: island.system.batteryAvailable ? island.system.batteryPercent / 100 : (island.system.lowestPeripheralBattery?.percent || 0) / 100
                accentColor: island.system.batteryAvailable ? island.theme.powerProfileColor(island.powerProfile.current) : island.theme.warning
                compactIconSize: 18
                compactIcon: island.system.batteryAvailable ? island.system.batteryLevelIcon : "󰂯"
                Accessible.name: island.system.batteryAvailable ? "Laptop battery " + island.system.batteryPercent + "%" : (island.system.lowestPeripheralBattery?.name || "Peripheral") + " " + (island.system.lowestPeripheralBattery?.percent || 0) + "%"
            }
            Text {
                visible: !island.compact
                width: 24
                height: 38
                anchors.verticalCenter: parent.verticalCenter
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                text: "󰅀"
                color: island.theme.textMuted
                font.family: "Symbols Nerd Font"
                font.pixelSize: island.theme.fontSize(20)
            }
        }

        StateLayer {
            id: statusPress
            showHover: !island.frameConnected
            theme: island.theme
            motion: island.motion
            cornerRadius: island.theme.radiusIsland
            exponent: Math.min(4, island.theme.squircleExponent)
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            Accessible.role: Accessible.Button
            Accessible.name: "Open system controls. Secondary action: inspect current status"
            onActivated: event => {
                if (event.button === Qt.RightButton)
                    island.inspectRequested();
                else
                    island.activated();
            }
            onWheel: event => {
                if (event.angleDelta.y !== 0 && island.system.audioAvailable) {
                    island.system.adjustVolume((event.angleDelta.y > 0 ? 1 : -1) * island.system.volumeStep);
                    event.accepted = true;
                }
            }
        }
    }
}
