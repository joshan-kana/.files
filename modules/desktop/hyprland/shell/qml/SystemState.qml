import QtQuick
import Quickshell.Bluetooth
import Quickshell.Hyprland
import Quickshell.Networking
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import "AudioRouting.js" as Routing

QtObject {
    id: system
    required property RuntimeConfig runtime

    property PreferenceStore sessionPreferences: PreferenceStore {
        category: "Session"
        defaults: ({
                restoreWindowsOnExit: system.runtime.restoreWindowsOnExit
            })
    }
    readonly property bool restoreWindowsOnExit: sessionPreferences.value("restoreWindowsOnExit")

    function resetSessionPreferences(): void {
        sessionPreferences.resetAll();
    }

    function toggleRestoreWindows(): void {
        sessionPreferences.set("restoreWindowsOnExit", !restoreWindowsOnExit);
    }

    // Session-only inhibition, with a wall-clock deadline so elapsed time
    // during suspension does not extend a timed request.
    property bool idleInhibited: false
    property int idleInhibitMinutes: 0
    property double idleInhibitDeadline: 0
    property Timer idleInhibitExpiry: Timer {
        interval: 10000
        repeat: true
        running: system.idleInhibited && system.idleInhibitDeadline > 0
        onTriggered: {
            if (Date.now() >= system.idleInhibitDeadline)
                system.cancelIdleInhibition();
        }
    }
    onIdleInhibitedChanged: {
        if (!idleInhibited) {
            idleInhibitMinutes = 0;
            idleInhibitDeadline = 0;
        }
    }
    function setIdleInhibitMinutes(minutes: int): void {
        if (!Number.isSafeInteger(minutes) || minutes < 0 || minutes * 60000 > 8640000000000000 - Date.now())
            return;
        idleInhibitMinutes = minutes;
        idleInhibitDeadline = minutes > 0 ? Date.now() + minutes * 60000 : 0;
        idleInhibited = true;
    }
    function cancelIdleInhibition(): void {
        idleInhibited = false;
    }
    function toggleIdleInhibited(): void {
        if (idleInhibited)
            cancelIdleInhibition();
        else
            setIdleInhibitMinutes(0);
    }

    readonly property var audioSink: Pipewire.defaultAudioSink
    readonly property bool audioAvailable: audioSink !== null && audioSink.audio !== null
    readonly property real volumeStep: runtime.adjustmentSteps.volumePercent / 100
    readonly property real volume: audioAvailable ? audioSink.audio.volume : 0
    readonly property int volumePercent: Math.round(volume * 100)
    readonly property bool muted: audioAvailable ? audioSink.audio.muted : false
    readonly property var audioSource: {
        const preferred = Pipewire.defaultAudioSource;
        if (preferred && preferred.audio)
            return preferred;
        // A virtual default source can lack a controllable audio interface.
        for (const node of pipewireNodes) {
            if (node && !node.isStream && !node.isSink && node.audio)
                return node;
        }
        return preferred;
    }
    readonly property bool microphoneAvailable: audioSource !== null && audioSource.audio !== null
    readonly property real microphoneVolume: microphoneAvailable ? audioSource.audio.volume : 0
    readonly property int microphoneVolumePercent: Math.round(microphoneVolume * 100)
    readonly property bool microphoneMuted: microphoneAvailable && audioSource.audio.muted

    // Hyprland reports live screencopy transitions on its existing IPC stream.
    // There is no portable query for already-active non-portal shares, so an
    // unobserved session is never presented as a verified inactive session.
    property bool screenShareObserved: false
    property var observedCaptures: ({})
    readonly property int screenShareCount: Object.values(observedCaptures).reduce((total, count) => total + count, 0)
    readonly property bool screenSharing: screenShareCount > 0
    property Connections shareEvents: Connections {
        target: Hyprland
        function onRawEvent(event): void {
            if (event.name !== "screencastv2")
                return;
            const fields = String(event.data || "").split(",");
            if (fields.length < 3 || !["0", "1"].includes(fields[0]))
                return;
            system.screenShareObserved = true;
            const key = fields[1] + ":" + fields.slice(2).join(",");
            // Match independent start/stop events by captured target.
            // This is not an inventory of sessions that predate shell start.
            const next = Object.assign({}, system.observedCaptures);
            const count = Math.max(0, (next[key] || 0) + (fields[0] === "1" ? 1 : -1));
            if (count > 0)
                next[key] = count;
            else
                delete next[key];
            system.observedCaptures = next;
        }
    }
    // Native screencopy includes screenshots and live previews, not only
    // portal screen sharing. Describe exactly what the compositor observes.
    readonly property string screenShareDescription: screenSharing ? screenShareCount + " compositor capture" + (screenShareCount === 1 ? "" : "s") + " observed · application unknown" : screenShareObserved ? "No current capture observed by this shell" : "Capture activity not yet observed"

    readonly property var pipewireNodes: Pipewire.nodes ? Pipewire.nodes.values : []
    // Peak monitors create internal PipeWire capture nodes. Never offer those
    // as application streams, or monitoring the mixer recursively produces
    // more peak monitors and destabilises the Qt node model.
    // PipeWire assigns the executable name to these native internal monitor
    // nodes, rather than the pw_stream_new name. Exclude both spellings.
    function isInternalPeak(node: var): bool {
        return node.name === "quickshell-peak-monitor" || node.name === ".quickshell-wrapped";
    }
    readonly property var audioStreams: pipewireNodes.filter(node => node !== null && node.isStream && node.isSink && node.audio !== null && !isInternalPeak(node))
    readonly property var audioInputStreams: pipewireNodes.filter(node => node !== null && node.isStream && !node.isSink && node.audio !== null && !isInternalPeak(node))
    // Shell-internal capture is not an application to adjust in the mixers.
    // Exclude monitor plumbing from the mixer to avoid recursively creating
    // peak monitors for peak monitors. These are not application audio.
    function isUserAudioStream(node: var): bool {
        const name = streamDisplayName(node);
        return !name.startsWith("desktop-shell-spectrum") && !name.startsWith("Quickshell Peak Detect");
    }
    readonly property var audioApplicationStreams: audioStreams.filter(node => isUserAudioStream(node))
    readonly property var audioCaptureStreams: audioInputStreams.filter(node => isUserAudioStream(node))
    // Only active native PipeWire links qualify as capture activity. A merely
    // unmuted microphone or an allocated stream is not evidence of capture.
    readonly property var activeCaptureStreams: audioCaptureStreams.filter(node => linkGroups.some(group => group.state === PwLinkState.Active && (group.source === node || group.target === node)))
    readonly property string captureDescription: !Pipewire.nodes ? "Input capture status unavailable" : activeCaptureStreams.length > 0 ? activeCaptureStreams.map(node => streamDisplayName(node)).join(", ") : "No active microphone stream observed"

    // Only physical PipeWire video sources count as cameras here. A virtual
    // screencast source is not a webcam, and direct V4L2 access remains unknown.
    readonly property var cameraNodes: pipewireNodes.filter(node => {
        if (!node || (node.type & PwNodeType.VideoSource) !== PwNodeType.VideoSource)
            return false;
        const properties = node.properties || {};
        return properties["device.api"] === "v4l2" || !!properties["api.v4l2.path"];
    })
    readonly property var activeCameraNodes: cameraNodes.filter(node => linkGroups.some(group => group.state === PwLinkState.Active && group.source === node))
    readonly property string cameraDescription: !Pipewire.nodes ? "PipeWire camera status unavailable" : activeCameraNodes.length > 0 ? activeCameraNodes.map(node => node.description || node.name || "Camera").join(", ") + " · active PipeWire link" : "No physical camera use observed on PipeWire · direct V4L2 access not monitored"

    readonly property var outputDevices: pipewireNodes.filter(node => node && !node.isStream && node.isSink && node.audio)
    readonly property var inputDevices: pipewireNodes.filter(node => node && !node.isStream && !node.isSink && node.audio)

    readonly property var linkGroups: Pipewire.linkGroups ? Pipewire.linkGroups.values : []

    function streamDevice(stream: var, capture: bool): var {
        return Routing.linkedDevice(linkGroups, stream, capture);
    }
    function stereoIndices(node: var): var {
        return node?.audio ? Routing.stereoIndices(Array.from(node.audio.channels), PwAudioChannel.FrontLeft, PwAudioChannel.FrontRight) : null;
    }
    function balance(node: var): real {
        return node?.audio ? Routing.balance(Array.from(node.audio.volumes), stereoIndices(node)) : 0;
    }
    function setBalance(node: var, position: real): void {
        if (!node?.audio)
            return;
        const values = Routing.balancedVolumes(Array.from(node.audio.volumes), stereoIndices(node), position);
        if (values)
            node.audio.volumes = values;
    }
    function preferredAudioDevice(microphone: bool): var {
        return microphone ? Pipewire.preferredDefaultAudioSource : Pipewire.preferredDefaultAudioSink;
    }

    function selectAudioDevice(microphone: bool, device: var): void {
        if (!device)
            return;
        if (microphone)
            Pipewire.preferredDefaultAudioSource = device;
        else
            Pipewire.preferredDefaultAudioSink = device;
    }

    function cycleAudioDevice(microphone: bool): void {
        const devices = microphone ? inputDevices : outputDevices;
        if (devices.length < 2)
            return;
        const current = microphone ? audioSource : audioSink;
        const index = devices.indexOf(current);
        const next = devices[(index + 1) % devices.length];
        selectAudioDevice(microphone, next);
    }

    property PwObjectTracker audioTracker: PwObjectTracker {
        objects: [system.audioSink, system.audioSource].filter(node => node !== null).concat(system.audioStreams).concat(system.audioInputStreams).concat(system.linkGroups)
    }

    readonly property var networkDevices: Networking.devices ? Networking.devices.values : []
    readonly property var wifiDevice: {
        for (const device of networkDevices) {
            if (device.type === DeviceType.Wifi)
                return device;
        }

        return null;
    }
    readonly property bool wifiAvailable: wifiDevice !== null
    readonly property bool wifiEnabled: Networking.wifiEnabled
    readonly property bool wifiHardwareEnabled: Networking.wifiHardwareEnabled
    readonly property var wifiNetworks: wifiDevice && wifiDevice.networks ? wifiDevice.networks.values : []
    readonly property string connectivityText: NetworkConnectivity.toString(Networking.connectivity)
    readonly property var connectedNetworkDevice: {
        let wired = null;

        for (const device of networkDevices) {
            if (!device.connected)
                continue;

            if (device.type === DeviceType.Wifi)
                return device;

            if (device.type === DeviceType.Wired && wired === null)
                wired = device;
        }

        return wired;
    }

    readonly property var connectedNetwork: {
        if (!connectedNetworkDevice || !connectedNetworkDevice.networks)
            return null;

        for (const network of connectedNetworkDevice.networks.values) {
            if (network.connected)
                return network;
        }

        return null;
    }

    readonly property bool networkConnected: connectedNetworkDevice !== null
    readonly property bool wifiConnected: connectedNetworkDevice !== null && connectedNetworkDevice.type === DeviceType.Wifi
    readonly property string networkName: {
        if (!connectedNetworkDevice)
            return "Offline";

        if (connectedNetworkDevice.type === DeviceType.Wifi)
            return connectedNetwork && connectedNetwork.name ? connectedNetwork.name : "Wi-Fi";

        if (connectedNetworkDevice.type === DeviceType.Wired)
            return "ETH " + connectedNetworkDevice.name;

        return connectedNetworkDevice.name || "Connected";
    }

    readonly property var bluetoothAdapter: Bluetooth.defaultAdapter
    readonly property bool bluetoothAvailable: bluetoothAdapter !== null
    readonly property bool bluetoothEnabled: bluetoothAvailable && bluetoothAdapter.enabled
    readonly property bool bluetoothDiscovering: bluetoothAvailable && bluetoothAdapter.discovering
    readonly property var bluetoothAdapterDevices: bluetoothAvailable && bluetoothAdapter.devices ? bluetoothAdapter.devices.values : []
    readonly property var bluetoothDevices: Bluetooth.devices ? Bluetooth.devices.values : []
    readonly property int bluetoothConnectedCount: {
        let count = 0;
        for (const device of bluetoothDevices) {
            if (device.connected)
                count++;
        }
        return count;
    }

    readonly property var battery: UPower.displayDevice
    readonly property bool batteryAvailable: battery !== null && battery.ready && battery.isLaptopBattery
    readonly property int batteryPercent: batteryAvailable ? Math.round(battery.percentage * 100) : 0
    readonly property string batteryLevelIcon: batteryPercent <= 20 ? "󰁺" : batteryPercent < 65 ? "󰁾" : "󰁹"
    readonly property var peripheralBatteries: {
        const values = [];
        const names = new Set();
        for (const device of UPower.devices?.values || []) {
            if (!device?.ready || !device.isPresent || device.isLaptopBattery || device.powerSupply || !Number.isFinite(device.percentage) || device.percentage < 0 || device.percentage > 1)
                continue;
            const name = device.model || "Peripheral";
            names.add(name.toLowerCase());
            values.push({
                name,
                percent: Math.round(device.percentage * 100)
            });
        }
        for (const device of bluetoothDevices) {
            if (!device.connected || !device.batteryAvailable || !Number.isFinite(device.battery))
                continue;
            const name = device.name || device.deviceName || "Bluetooth device";
            if (!names.has(name.toLowerCase()))
                values.push({
                    name,
                    percent: Math.round(device.battery * 100)
                });
        }
        return values.sort((left, right) => left.percent - right.percent);
    }
    readonly property var lowestPeripheralBattery: peripheralBatteries.length > 0 ? peripheralBatteries[0] : null

    readonly property var trayItems: SystemTray.items ? SystemTray.items.values : []
    readonly property int trayCount: trayItems.length

    function setWifiEnabled(enabled: bool): void {
        Networking.wifiEnabled = enabled;
    }

    function setBluetoothEnabled(enabled: bool): void {
        if (bluetoothAvailable)
            bluetoothAdapter.enabled = enabled;
    }

    function setBluetoothDiscovering(discovering: bool): void {
        if (bluetoothAvailable && bluetoothAdapter.enabled)
            bluetoothAdapter.discovering = discovering;
    }

    function streamDisplayName(stream): string {
        if (!stream)
            return "Unknown stream";

        const properties = stream.properties || {};
        return properties["application.name"] || properties["media.name"] || stream.description || stream.nickname || stream.name || "Audio stream";
    }

    function streamTechnicalName(stream): string {
        if (!stream)
            return "";

        const properties = stream.properties || {};
        const process = properties["application.process.binary"] || properties["application.process.id"] || "";
        const media = properties["media.name"] || "";

        if (process && media && process !== media)
            return process + " // " + media;
        return process || media || stream.name || ("NODE " + stream.id);
    }

    function setStreamVolume(stream, value: real): void {
        if (!stream || !stream.audio)
            return;

        stream.audio.volume = Math.max(0, Math.min(1, value));
    }

    function adjustStreamVolume(stream, delta: real): void {
        if (!stream || !stream.audio)
            return;

        setStreamVolume(stream, stream.audio.volume + delta);
    }

    function toggleStreamMute(stream): void {
        if (stream && stream.audio)
            stream.audio.muted = !stream.audio.muted;
    }

    function setVolume(value: real): void {
        if (!audioAvailable)
            return;

        audioSink.audio.volume = Math.max(0, Math.min(1, value));
    }

    function adjustVolume(delta: real): void {
        setVolume(volume + delta);
    }

    function toggleMute(): void {
        if (audioAvailable)
            audioSink.audio.muted = !audioSink.audio.muted;
    }

    function setMicrophoneVolume(value: real): void {
        if (microphoneAvailable)
            audioSource.audio.volume = Math.max(0, Math.min(1, value));
    }

    function toggleMicrophoneMute(): void {
        if (microphoneAvailable)
            audioSource.audio.muted = !audioSource.audio.muted;
    }
}
