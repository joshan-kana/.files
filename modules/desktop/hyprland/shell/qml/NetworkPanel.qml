pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "DesktopIcons.js" as DesktopIcons
import Quickshell.Io
import Quickshell.Networking
import "NetworkProfiles.js" as Profiles

Item {
    id: panel

    required property SystemState system
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    signal keyboardRequested

    // The active Network detail owns its actions and local key navigation.
    // The hub still owns navigation between views and text focus precedence.
    readonly property var helpBindings: hotspotConfirmation.length > 0 ? [
        {
            key: runtime.shellHint("NetworkPanel.confirmHotspot"),
            action: "Confirm hotspot"
        },
        {
            key: runtime.shellHint("NetworkPanel.cancelHotspot"),
            action: "Cancel hotspot"
        }
    ] : [
        {
            key: runtime.shellHint("NetworkPanel.select"),
            action: "Select network",
            visible: selectedItemsAvailable
        },
        {
            key: runtime.shellHint("NetworkPanel.connect"),
            action: "Join / disconnect",
            visible: selectedItemsAvailable && (!savedView || savedSelected?.supported === true)
        },
        {
            key: runtime.shellHint("NetworkPanel.toggleWifi"),
            action: "Toggle Wi-Fi",
            visible: system.wifiAvailable && !savedView
        },
        {
            key: runtime.shellHint("NetworkPanel.saved"),
            action: "Toggle saved connections"
        },
        {
            key: runtime.shellHint("NetworkPanel.detail"),
            action: "Show connection details",
            visible: !detailView
        },
        {
            key: runtime.shellHint("NetworkPanel.refresh"),
            action: "Refresh current view",
            visible: detailView || savedView
        },
        {
            key: runtime.shellHint("NetworkPanel.shareWifi"),
            action: "Share Wi-Fi QR",
            visible: shareAvailable
        },
        {
            key: runtime.shellHint("NetworkPanel.hotspot"),
            action: "Start hotspot",
            visible: hotspotAvailable
        },
        {
            key: runtime.shellHint("NetworkPanel.checkConnectivity"),
            action: "Check connectivity policy",
            visible: canCheckConnectivity
        },
        {
            key: runtime.shellHint("NetworkPanel.advanced"),
            action: "Advanced network editor",
            visible: runtime.networkConnectionEditor.length > 0
        }
    ].filter(entry => entry.visible !== false)
    readonly property bool selectedItemsAvailable: savedView ? savedProfiles.length > 0 : system.wifiAvailable && system.wifiEnabled && networks.length > 0

    property bool open: false
    property int selectedIndex: 0
    property var pendingNetwork: null
    property string password: ""
    property string statusText: ""
    property bool statusError: false
    // Completed operations remain reportable after the panel is dismissed.
    property bool unseenOperationResult: false

    // Credentials stay in memory only during an explicitly opened QR view.
    property string shareText: ""
    // A previous request can still emit after close/reopen. Only the view
    // session which explicitly requested credentials may receive its output.
    property bool shareRequested: false
    property bool apSupported: false
    property bool apKnown: false
    property alias hotspotConfirmation: internalHotspotGuard.pending
    property ConfirmationState hotspotGuard: ConfirmationState {
        id: internalHotspotGuard
        onExpired: panel.statusText = "Hotspot confirmation expired"
    }
    readonly property string wifiDeviceName: system.wifiDevice?.name || ""
    readonly property bool shareAvailable: system.wifiConnected && wifiDeviceName.length > 0
    readonly property bool hotspotAvailable: system.wifiAvailable && apKnown && apSupported && !hotspotOperation.running

    Process {
        id: wifiCapability
        stdout: StdioCollector {
            id: wifiCapabilityOutput
        }
        onExited: (code, status) => {
            if (!panel.open)
                return;
            panel.apKnown = code === 0;
            panel.apSupported = code === 0 && wifiCapabilityOutput.text.trim().toLowerCase() === "yes";
        }
    }
    Process {
        id: wifiShare
        // Never retain credentials in an opaque StdioCollector after the panel
        // closes: stream into the explicitly cleared, session-only view.
        stdout: SplitParser {
            onRead: line => {
                if (panel.open && panel.shareRequested && panel.shareAvailable && panel.shareText.length < 12288)
                    panel.shareText += line + "\n";
            }
        }
        onExited: (code, status) => {
            const requested = panel.shareRequested;
            panel.shareRequested = false;
            if (!requested || !panel.open || !panel.shareAvailable)
                return;
            const available = code === 0 && /[\u2580-\u259F]/.test(panel.shareText);
            if (!available)
                panel.shareText = "";
            panel.statusError = !available;
            panel.statusText = available ? "NetworkManager sharing · visible until dismissed" : "Wi-Fi QR unavailable or credentials inaccessible";
        }
    }
    Process {
        id: hotspotOperation
        stderr: StdioCollector {
            id: hotspotError
        }
        onExited: (code, status) => {
            panel.statusError = code !== 0;
            panel.statusText = code === 0 ? "HOTSPOT REQUEST ACCEPTED · VERIFY IN NETWORKMANAGER" : "Hotspot failed: " + hotspotError.text.trim().slice(0, 120);
            panel.unseenOperationResult = !panel.open;
            panel.hotspotGuard.cancel();
            panel.refreshSaved();
            panel.refreshDetails();
        }
    }
    function revealWifi(): void {
        if (shareText.length > 0) {
            shareRequested = false;
            shareText = "";
            keyboardRequested();
            return;
        }
        if (!shareAvailable || wifiShare.running)
            return;
        statusError = false;
        statusText = "READING NETWORKMANAGER WI-FI SHARE";
        shareRequested = true;
        wifiShare.exec([runtime.nmcli, "--colors", "no", "device", "wifi", "show-password", "ifname", wifiDeviceName]);
    }
    function requestHotspot(): void {
        if (!hotspotAvailable || profileEditing || passwordPrompt || detailView || hotspotConfirmation.length > 0)
            return;
        hotspotGuard.request(wifiDeviceName);
        statusText = "CONFIRM · activating hotspot may interrupt this Wi-Fi connection";
        keyboardRequested();
    }
    function confirmHotspot(): void {
        if (!hotspotAvailable || !hotspotGuard.confirm(wifiDeviceName))
            return;
        shareRequested = false;
        shareText = "";
        statusError = false;
        statusText = "STARTING NETWORKMANAGER HOTSPOT";
        // Let NetworkManager generate credentials without exposing them in argv.
        hotspotOperation.exec([runtime.nmcli, "--wait", "20", "device", "wifi", "hotspot", "ifname", wifiDeviceName]);
    }
    function cancelHotspot(): void {
        hotspotGuard.cancel();
        statusText = "";
        keyboardRequested();
    }

    // NetworkManager remains the owner of saved profiles. Query only on entry
    // and after an explicit operation, never poll while Controls is idle.
    property bool savedView: false
    property var savedProfiles: []
    property int savedIndex: 0
    property string actionUuid: ""
    property bool detailView: false
    property bool detailConnected: false
    property string detailName: ""
    property string detailDevice: ""
    property string detailType: ""
    property string detailUuid: ""
    property var detailRows: []
    property var detailBaseRows: []
    property bool detailError: false
    property string profileQueryUuid: ""
    property bool profileEditing: false
    property bool profileTextEditing: false
    property int profileFieldIndex: 0
    property string editUuid: ""
    property var profileFields: []
    property var profileOriginal: ({})
    property var profileDraft: ({})
    property bool profileReady: false
    readonly property bool connectivityCheckBusy: connectivityPolicyQuery.running || connectivityCheck.running
    readonly property bool canCheckConnectivity: open && !passwordPrompt && !profileEditing && !connectivityCheckBusy && !profileBusy
    function triggerRefresh(): void {
        if (refreshHeader.visible)
            refreshHeader.trigger();
    }
    function triggerConnectivityCheck(): void {
        connectivityCheckAction.trigger();
    }
    function checkConnectivity(): void {
        if (!canCheckConnectivity)
            return;
        statusText = "Checking NetworkManager policy…";
        statusError = false;
        connectivityPolicyQuery.exec([runtime.busctl, "--system", "--json=short", "--timeout=5s", "get-property", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager", "ConnectivityCheckAvailable", "ConnectivityCheckEnabled"]);
    }
    Process {
        id: connectivityPolicyQuery
        stdout: StdioCollector {
            id: connectivityPolicyOutput
        }
        onExited: (code, status) => {
            if (!panel.open)
                return;
            const policy = code === 0 ? Profiles.connectivityPolicy(connectivityPolicyOutput.text) : null;
            if (policy === null || !policy.available || !policy.enabled) {
                panel.statusText = policy === null ? "Connectivity check policy unavailable" : !policy.available ? "Connectivity probe not configured" : "Connectivity probe disabled";
                panel.statusError = policy === null;
                return;
            }
            panel.statusText = "Checking connectivity…";
            connectivityCheck.exec([panel.runtime.busctl, "--system", "--json=short", "--timeout=15s", "call", "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager", "org.freedesktop.NetworkManager", "CheckConnectivity"]);
        }
    }
    Process {
        id: connectivityCheck
        stdout: StdioCollector {
            id: connectivityOutput
        }
        onExited: (code, status) => {
            if (!panel.open)
                return;
            const result = code === 0 ? Profiles.connectivityResult(connectivityOutput.text) : null;
            panel.statusText = result || "Connectivity check failed";
            panel.statusError = result === null;
        }
    }
    readonly property bool foregroundBusy: wifiShare.running || hotspotOperation.running || profileAction.running || editApply.running || editQuery.running || connectivityCheckBusy || detailPending || networks.some(network => network.stateChanging)
    readonly property bool profileBusy: editQuery.running || editApply.running
    readonly property bool profileEditable: savedView && savedSelected && ["802-11-wireless", "802-3-ethernet"].includes(savedSelected.kind) && detailUuid === savedSelected.uuid

    Process {
        id: editQuery
        stdout: StdioCollector {
            id: editOutput
        }
        onExited: function (code, status) {
            if (!panel.profileEditing || panel.editUuid !== panel.detailUuid)
                return;
            const values = Profiles.parseProfile(editOutput.text, panel.profileFields);
            panel.profileReady = code === 0 && panel.profileFields.every(field => Object.prototype.hasOwnProperty.call(values, field.key));
            if (panel.profileReady) {
                panel.profileOriginal = values;
                panel.profileDraft = Object.assign({}, values);
                panel.statusText = "Edit saved settings · active link unchanged";
            } else {
                panel.statusText = "Could not read saved profile";
                panel.statusError = true;
            }
        }
    }

    Process {
        id: editApply
        stderr: StdioCollector {
            id: editError
        }
        onExited: function (code, status) {
            panel.statusError = code !== 0;
            panel.unseenOperationResult = !panel.open;
            if (code === 0) {
                panel.profileOriginal = Object.assign({}, panel.profileDraft);
                panel.statusText = "Saved · changes take effect on next connection";
                panel.refreshDetails();
            } else {
                panel.statusText = "Save failed // " + editError.text.trim().slice(0, 120);
            }
        }
    }

    function openProfileEditor(): void {
        if (!detailView || !profileEditable || !detailUuid || profileBusy)
            return;
        profileFields = Profiles.editableFields(savedSelected.kind);
        editUuid = detailUuid;
        profileReady = false;
        profileEditing = true;
        profileFieldIndex = 0;
        statusError = false;
        statusText = "Reading saved settings…";
        editQuery.exec([runtime.nmcli, "--escape", "yes", "-t", "-f", profileFields.map(field => field.key).join(","), "connection", "show", "uuid", editUuid]);
        keyboardRequested();
    }

    function closeProfileEditor(): void {
        if (editApply.running)
            return;
        profileTextEditing = false;
        profileEditing = false;
        profileReady = false;
        statusText = "";
        statusError = false;
        keyboardRequested();
    }

    function stageProfileValue(key: string, value: string): void {
        profileDraft = Object.assign({}, profileDraft, {
            [key]: value
        });
    }

    function adjustProfileField(delta: int): void {
        if (!profileReady || profileBusy)
            return;
        const field = profileFields[profileFieldIndex];
        if (!field)
            return;
        if (field.choices) {
            const index = field.choices.indexOf(profileDraft[field.key]);
            stageProfileValue(field.key, field.choices[(index + delta + field.choices.length) % field.choices.length]);
        } else if (field.minimum !== undefined) {
            stageProfileValue(field.key, String(Math.max(field.minimum, Math.min(field.maximum, Number(profileDraft[field.key]) + delta))));
        }
    }

    function editProfileField(): void {
        if (!profileReady || profileBusy)
            return;
        const field = profileFields[profileFieldIndex];
        if (!field)
            return;
        if (field.choices || field.minimum !== undefined) {
            adjustProfileField(1);
            return;
        }
        profileTextEditing = true;
        profileInput.text = profileDraft[field.key] || "";
        profileInput.forceActiveFocus();
        profileInput.selectAll();
    }

    function finishProfileText(save: bool): void {
        if (save)
            stageProfileValue(profileFields[profileFieldIndex].key, profileInput.text.trim());
        profileTextEditing = false;
        keyboardRequested();
    }

    function saveProfile(): void {
        if (!profileReady || profileBusy || editUuid !== detailUuid)
            return;
        try {
            const args = Profiles.modification(editUuid, profileFields, profileOriginal, profileDraft);
            if (args.length === 4) {
                statusText = "No changes";
                return;
            }
            statusError = false;
            statusText = "Saving profile…";
            editApply.exec([runtime.nmcli].concat(args));
        } catch (error) {
            statusError = true;
            statusText = String(error);
        }
    }

    readonly property bool detailPending: detailProcess.running || profileDetailsProcess.running

    property StdioCollector profileDetailsOutput: StdioCollector {}
    property Process profileDetailsProcess: Process {
        stdout: panel.profileDetailsOutput
        onExited: (exitCode, exitStatus) => {
            if (!panel.detailView || panel.detailConnected || panel.profileQueryUuid !== panel.detailUuid)
                return;
            panel.detailError = exitCode !== 0;
            panel.detailRows = panel.detailBaseRows.concat(exitCode === 0 ? panel.parseProfileDetails(panel.profileDetailsOutput.text) : [
                {
                    label: "CONFIG STATUS",
                    value: "SAVED PROFILE NO LONGER AVAILABLE"
                }
            ]);
        }
    }

    // These settings are already exposed by Quickshell's NetworkManager
    // backend for discovered networks. Only offline or otherwise unexposed
    // profiles require the full `nmcli connection show` fallback.
    readonly property var allowedProfileFields: ({
            "connection.interface-name": "DEVICE CONFIG",
            "connection.autoconnect": "AUTO CONNECT",
            "ipv4.method": "IPv4 MODE",
            "ipv4.addresses": "IPv4 CONFIG",
            "ipv4.gateway": "GATEWAY CONFIG",
            "ipv4.dns": "DNS CONFIG",
            "ipv6.method": "IPv6 MODE",
            "ipv6.addresses": "IPv6 CONFIG",
            "ipv6.gateway": "IPv6 GATEWAY",
            "ipv6.dns": "IPv6 DNS"
        })

    function displayProfileFields(values: var): var {
        return Object.keys(allowedProfileFields).filter(key => values[key] !== undefined && values[key] !== "" && values[key] !== "--").map(key => ({
                    label: allowedProfileFields[key],
                    value: values[key]
                }));
    }

    function parseProfileDetails(source: string): var {
        // Never request or render credentials, PSKs, keys or VPN secrets.
        const values = {};
        for (const line of source.split("\n")) {
            const fields = splitNmcli(line);
            const key = fields[0];
            const value = fields.slice(1).join(":").trim();
            if (Object.prototype.hasOwnProperty.call(allowedProfileFields, key) && value && value !== "--")
                values[key] = value;
        }
        return displayProfileFields(values);
    }

    function nativeProfile(uuid: string): var {
        for (const device of system.networkDevices) {
            for (const network of device.networks ? device.networks.values : []) {
                for (const settings of network.nmSettings || []) {
                    if (settings.uuid === uuid)
                        return settings;
                }
            }
        }
        return null;
    }

    function nativeProfileDetails(settings: var): var {
        const source = settings.read();
        if (!source || typeof source !== "object")
            return [];
        const values = {};
        for (const key of Object.keys(allowedProfileFields)) {
            const dot = key.indexOf(".");
            const group = source[key.slice(0, dot)];
            const raw = group && group[key.slice(dot + 1)];
            if (raw === undefined || raw === null || raw === "")
                continue;
            const display = Array.isArray(raw) ? raw.map(item => typeof item === "object" ? JSON.stringify(item) : String(item)).join(" · ") : String(raw);
            if (display !== "" && display !== "--")
                values[key] = display;
        }
        return displayProfileFields(values);
    }

    property StdioCollector detailOutput: StdioCollector {}
    property Process detailProcess: Process {
        stdout: panel.detailOutput
        onExited: (exitCode, exitStatus) => {
            if (!panel.detailView)
                return;
            if (exitCode !== 0) {
                panel.detailError = true;
                return;
            }
            panel.detailRows = panel.parseLinkDetails(panel.detailOutput.text);
            panel.detailError = panel.detailRows.length === 0;
        }
    }

    function parseLinkDetails(source: string): var {
        const all = [];
        let info = null;
        for (const line of source.split("\n")) {
            const fields = splitNmcli(line);
            if (fields.length < 2)
                continue;
            const field = fields[0].replace(/\[\d+\]$/, "");
            const value = fields.slice(1).join(":").trim();
            if (field === "GENERAL.DEVICE") {
                info = {
                    name: value,
                    properties: {}
                };
                all.push(info);
            }
            if (info && value.length > 0) {
                if (!info.properties[field])
                    info.properties[field] = [];
                info.properties[field].push(value);
            }
        }
        const current = all.find(device => device.name === detailDevice) || all.find(device => (device.properties["GENERAL.CONNECTION"] || []).includes(detailName)) || (detailDevice.length === 0 ? all.find(device => (device.properties["GENERAL.STATE"] || []).some(value => value.startsWith("100"))) : null);
        if (!current)
            return [];
        const values = current.properties;
        const result = [];
        const add = (label, property, maximum) => {
            const matches = (values[property] || []).slice(0, maximum);
            if (matches.length > 0)
                result.push({
                    label,
                    value: matches.join(" · ")
                });
        };
        add("DEVICE", "GENERAL.DEVICE", 1);
        add("CONNECTION", "GENERAL.CONNECTION", 1);
        add("STATUS", "GENERAL.STATE", 1);
        add("IPv4", "IP4.ADDRESS", 2);
        add("GATEWAY", "IP4.GATEWAY", 1);
        add("DNS", "IP4.DNS", 3);
        add("IPv6", "IP6.ADDRESS", 2);
        add("IPv6 GATEWAY", "IP6.GATEWAY", 1);
        add("IPv6 DNS", "IP6.DNS", 2);
        add("MAC", "GENERAL.HWADDR", 1);
        add("MTU", "GENERAL.MTU", 1);
        return result;
    }

    function refreshDetails(): void {
        if (!detailView || runtime.nmcli.length === 0)
            return;
        detailError = false;
        if (!detailConnected) {
            if (detailUuid.length === 0 || profileDetailsProcess.running)
                return;
            const native = nativeProfile(detailUuid);
            if (native) {
                const rows = nativeProfileDetails(native);
                if (rows.length > 0) {
                    detailRows = detailBaseRows.concat(rows);
                    return;
                }
            }
            profileQueryUuid = detailUuid;
            profileDetailsProcess.exec([runtime.nmcli, "--escape", "yes", "-t", "-f", "connection.interface-name,connection.autoconnect,ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv6.method,ipv6.addresses,ipv6.gateway,ipv6.dns", "connection", "show", "uuid", detailUuid]);
            return;
        }
        if (!detailProcess.running)
            detailProcess.exec([runtime.nmcli, "--escape", "yes", "-t", "-f", "GENERAL.DEVICE,GENERAL.CONNECTION,GENERAL.STATE,GENERAL.HWADDR,GENERAL.MTU,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY,IP6.DNS", "device", "show"]);
    }

    function toggleDetailView(): void {
        if (passwordPrompt)
            return;
        if (profileEditing) {
            closeProfileEditor();
            return;
        }
        if (detailView) {
            detailView = false;
            detailRows = [];
            detailBaseRows = [];
            keyboardRequested();
            return;
        }
        const profile = savedView ? savedSelected : selectedNetwork();
        detailName = profile ? profile.name : system.networkName;
        detailDevice = savedView && profile && profile.connected ? profile.device : "";
        detailType = savedView && profile ? profile.label : system.wifiAvailable ? "WI-FI" : "WIRED";
        detailUuid = savedView && profile ? profile.uuid : "";
        detailConnected = profile ? Boolean(profile.connected) : system.networkConnected;
        detailRows = detailConnected ? [] : [
            {
                label: "PROFILE",
                value: detailName || "UNAVAILABLE"
            },
            {
                label: "TYPE",
                value: detailType
            },
            {
                label: "STATUS",
                value: "DISCONNECTED"
            },
            {
                label: "UUID",
                value: detailUuid || "NO PROFILE"
            }
        ];
        detailBaseRows = detailRows;
        detailError = false;
        detailView = true;
        refreshDetails();
        keyboardRequested();
    }

    readonly property bool actionBusy: profileAction.running
    readonly property var savedSelected: savedProfiles.length > 0 ? savedProfiles[Math.max(0, Math.min(savedIndex, savedProfiles.length - 1))] : null

    property StdioCollector profilesOutput: StdioCollector {}
    property StdioCollector profileError: StdioCollector {}
    property Process profilesQuery: Process {
        stdout: panel.profilesOutput
        stderr: panel.profileError
        onExited: (exitCode, exitStatus) => {
            if (exitCode === 0) {
                panel.savedProfiles = panel.parseProfiles(panel.profilesOutput.text);
                panel.savedIndex = Math.min(panel.savedIndex, Math.max(0, panel.savedProfiles.length - 1));
            } else {
                panel.statusText = "SAVED PROFILES UNAVAILABLE";
                panel.statusError = true;
            }
        }
    }

    property StdioCollector actionError: StdioCollector {}
    property Process profileAction: Process {
        stderr: panel.actionError
        onExited: (exitCode, exitStatus) => {
            panel.statusText = exitCode === 0 ? "CONNECTION UPDATED" : "CONNECTION FAILED // " + panel.actionError.text.trim().slice(0, 115);
            panel.statusError = exitCode !== 0;
            panel.unseenOperationResult = !panel.open;
            panel.actionUuid = "";
            panel.refreshSaved();
            if (panel.detailView)
                panel.refreshDetails();
        }
    }

    function splitNmcli(line: string): var {
        const fields = [];
        let current = "";
        let escapeNext = false;
        for (const character of line) {
            if (escapeNext) {
                current += character;
                escapeNext = false;
            } else if (character === "\\") {
                escapeNext = true;
            } else if (character === ":") {
                fields.push(current);
                current = "";
            } else {
                current += character;
            }
        }
        fields.push(current);
        return fields;
    }

    function parseProfiles(output: string): var {
        const parsed = [];
        for (const line of output.split("\n")) {
            const fields = splitNmcli(line);
            if (fields.length !== 4 || !/^[a-f0-9-]{36}$/i.test(fields[0]))
                continue;
            const kind = fields[1];
            const supported = kind === "802-11-wireless" || kind === "vpn" || kind === "wireguard";
            const label = kind === "802-11-wireless" ? "WI-FI" : kind === "802-3-ethernet" ? "ETHERNET" : kind === "wireguard" || kind === "vpn" ? "VPN" : "SYSTEM";
            parsed.push({
                uuid: fields[0],
                kind,
                name: fields[2],
                device: fields[3],
                connected: fields[3] !== "--" && fields[3].length > 0,
                label,
                supported
            });
        }
        return parsed.slice(0, 100);
    }

    function refreshSaved(): void {
        if (runtime.nmcli.length > 0 && !profilesQuery.running)
            profilesQuery.exec([runtime.nmcli, "--escape", "yes", "-t", "-f", "UUID,TYPE,NAME,DEVICE", "connection", "show"]);
    }

    function toggleSavedView(): void {
        if (passwordPrompt)
            return;
        detailView = false;
        savedView = !savedView;
        statusText = "";
        statusError = false;
        if (savedView)
            refreshSaved();
        keyboardRequested();
    }

    function activateSaved(): void {
        const profile = savedSelected;
        if (!profile || !profile.supported || actionBusy || runtime.nmcli.length === 0)
            return;
        const action = profile.connected ? "down" : "up";
        actionUuid = profile.uuid;
        statusText = (profile.connected ? "DISCONNECTING // " : "CONNECTING // ") + profile.name;
        statusError = false;
        profileAction.exec([runtime.nmcli, "connection", action, "uuid", profile.uuid]);
    }

    readonly property var networks: system.wifiNetworks || []
    readonly property bool passwordPrompt: pendingNetwork !== null

    readonly property real bodyHeight: shareText.length > 0 ? 440 : profileEditing ? 448 : detailView ? Math.min(448, Math.max(252, detailPending ? 448 : detailRows.length * 60 + 16)) : savedView ? Math.min(430, Math.max(185, savedProfiles.length * 76)) : system.wifiAvailable && system.wifiEnabled ? Math.min(430, Math.max(185, networks.length * 96)) : emptyState.implicitHeight + panel.theme.spacing3 + panel.theme.spacing4
    implicitHeight: header.height + statusBanner.implicitHeight + panel.theme.spacing4 * 2 + bodyHeight + panel.theme.spacing3 + footer.implicitHeight
    visible: open

    function selectedNetwork(): var {
        if (networks.length === 0)
            return null;

        return networks[Math.max(0, Math.min(selectedIndex, networks.length - 1))];
    }

    function selectedNetworkIndex(): int {
        for (let index = 0; index < networks.length; index++) {
            if (networks[index].connected)
                return index;
        }

        return 0;
    }

    function openView(): void {
        open = true;
        shareText = "";
        shareRequested = false;
        hotspotGuard.cancel();
        apSupported = false;
        apKnown = false;
        if (wifiDeviceName && !wifiCapability.running)
            wifiCapability.exec([runtime.nmcli, "-g", "WIFI-PROPERTIES.AP", "device", "show", wifiDeviceName]);
        pendingNetwork = null;
        password = "";
        if (!unseenOperationResult && !hotspotOperation.running && !profileAction.running && !editApply.running) {
            statusText = "";
            statusError = false;
        }
        unseenOperationResult = false;
        selectedIndex = selectedNetworkIndex();
        savedView = false;
        detailView = false;
        savedIndex = 0;

        if (system.wifiDevice)
            system.wifiDevice.scannerEnabled = true;

        keyboardRequested();
    }

    function closeView(): void {
        if (system.wifiDevice)
            system.wifiDevice.scannerEnabled = false;

        pendingNetwork = null;
        password = "";
        shareText = "";
        shareRequested = false;
        hotspotGuard.cancel();
        if (!hotspotOperation.running && !profileAction.running && !editApply.running) {
            statusText = "";
            statusError = false;
        }
        savedView = false;
        detailView = false;
        detailRows = [];
        detailBaseRows = [];
        profileEditing = false;
        profileTextEditing = false;
        open = false;
        keyboardRequested();
    }

    function handleKey(key: int, modifiers: int, autoRepeat: bool): bool {
        if (passwordPrompt || profileTextEditing)
            return false;
        const matches = action => runtime.shellMatchesHint(action, key, modifiers);
        const up = runtime.shellNavigates("controls", "up", key, "all", modifiers);
        const down = runtime.shellNavigates("controls", "down", key, "all", modifiers);
        const left = runtime.shellNavigates("controls", "left", key, "all", modifiers);
        const right = runtime.shellNavigates("controls", "right", key, "all", modifiers);
        const back = key === runtime.shellKeyCode("controls", "Backspace");
        const enter = key === runtime.shellKeyCode("controls", "Return") || key === runtime.shellKeyCode("controls", "Enter");

        if (profileEditing) {
            if (matches("NetworkPanel.saveProfile")) {
                if (!autoRepeat)
                    saveProfile();
            } else if (up) {
                moveSelection(-1);
            } else if (down) {
                moveSelection(1);
            } else if (left) {
                adjustProfileField(-1);
            } else if (right) {
                adjustProfileField(1);
            } else if (enter) {
                if (!autoRepeat)
                    editProfileField();
            } else if (back) {
                closeProfileEditor();
            } else {
                return false;
            }
            return true;
        }
        // A confirmation reserves the whole detail's input scope.
        if (hotspotConfirmation.length > 0) {
            if (matches("NetworkPanel.confirmHotspot") && !autoRepeat)
                hotspotConfirmAction.trigger();
            else if (matches("NetworkPanel.cancelHotspot") && !autoRepeat)
                hotspotCancelAction.trigger();
            return true;
        }
        if (matches("NetworkPanel.shareWifi")) {
            if (!autoRepeat)
                wifiShareAction.trigger();
        } else if (matches("NetworkPanel.hotspot")) {
            if (!autoRepeat)
                hotspotAction.trigger();
        } else if (matches("NetworkPanel.checkConnectivity")) {
            if (!autoRepeat)
                connectivityCheckAction.trigger();
        } else if (matches("NetworkPanel.editProfile") && detailView) {
            if (!autoRepeat)
                openProfileEditor();
        } else if (up) {
            moveSelection(-1);
        } else if (down) {
            moveSelection(1);
        } else if (key === runtime.shellKeyCode("controls", "U") || key === runtime.shellKeyCode("controls", "PageUp") || key === runtime.shellKeyCode("controls", "PageDown") || (key === runtime.shellKeyCode("controls", "D") && !runtime.shellModifier("controls", "Shift", modifiers))) {
            moveHalfPage(key === runtime.shellKeyCode("controls", "U") || key === runtime.shellKeyCode("controls", "PageUp") ? -1 : 1);
        } else if (enter) {
            if (!autoRepeat)
                activateSelected();
        } else if (matches("NetworkPanel.detail")) {
            if (!autoRepeat)
                toggleDetailView();
        } else if (matches("NetworkPanel.refresh") && (detailView || savedView)) {
            if (!autoRepeat)
                triggerRefresh();
        } else if (matches("NetworkPanel.saved") && !detailView) {
            if (!autoRepeat)
                toggleSavedView();
        } else if (matches("NetworkPanel.toggleWifi") && !savedView) {
            if (!autoRepeat)
                toggleWifi();
        } else if (matches("NetworkPanel.advanced")) {
            if (!autoRepeat && runtime.networkConnectionEditor.length > 0)
                Quickshell.execDetached([runtime.networkConnectionEditor]);
        } else {
            return false;
        }
        return true;
    }

    function moveHalfPage(direction: int): void {
        if (detailView) {
            detailList.contentY = Math.max(0, Math.min(detailList.contentHeight - detailList.height, detailList.contentY + direction * detailList.height / 2));
            return;
        }
        if (savedView) {
            savedIndex = Math.max(0, Math.min(savedProfiles.length - 1, savedIndex + direction * 4));
            return;
        }
        const rowHeight = networkList.currentItem ? networkList.currentItem.height + networkList.spacing : 64;
        const rows = Math.max(1, Math.floor(networkList.height / Math.max(1, rowHeight) / 2));
        moveSelection(direction * rows);
    }

    function moveSelection(delta: int): void {
        if (profileEditing) {
            profileFieldIndex = Math.max(0, Math.min(profileFields.length - 1, profileFieldIndex + delta));
            profileList.positionViewAtIndex(profileFieldIndex, ListView.Contain);
            return;
        }
        if (detailView) {
            detailList.contentY = Math.max(0, Math.min(detailList.contentHeight - detailList.height, detailList.contentY + delta * 64));
            return;
        }
        if (savedView) {
            savedIndex = Math.max(0, Math.min(savedProfiles.length - 1, savedIndex + delta));
            return;
        }
        if (networks.length === 0)
            return;

        selectedIndex = Math.max(0, Math.min(networks.length - 1, selectedIndex + delta));
    }

    function supportsPsk(network): bool {
        return network && (network.security === WifiSecurityType.WpaPsk || network.security === WifiSecurityType.Wpa2Psk || network.security === WifiSecurityType.Sae);
    }

    function needsAdvancedConfiguration(network): bool {
        if (!network || network.known)
            return false;

        return network.security === WifiSecurityType.WpaEap || network.security === WifiSecurityType.Wpa2Eap || network.security === WifiSecurityType.Wpa3SuiteB192 || network.security === WifiSecurityType.StaticWep || network.security === WifiSecurityType.DynamicWep || network.security === WifiSecurityType.Leap || network.security === WifiSecurityType.Unknown;
    }

    function promptForPassword(network, message): void {
        pendingNetwork = network;
        password = "";
        statusText = message || ("PASSWORD // " + network.name);
        statusError = false;
        Qt.callLater(() => passwordInput.forceActiveFocus());
    }

    function cancelPassword(): void {
        pendingNetwork = null;
        password = "";
        statusText = "";
        statusError = false;
        keyboardRequested();
    }

    function submitPassword(): void {
        if (!pendingNetwork || password.length === 0)
            return;

        const network = pendingNetwork;
        const secret = password;

        password = "";
        pendingNetwork = null;
        statusText = "CONNECTING // " + network.name;
        statusError = false;
        network.connectWithPsk(secret);
        keyboardRequested();
    }

    function activateSelected(): void {
        if (profileEditing) {
            editProfileField();
            return;
        }
        if (detailView)
            return;
        if (savedView) {
            activateSaved();
            return;
        }
        const network = selectedNetwork();
        if (!network || network.stateChanging)
            return;

        statusText = "";
        statusError = false;

        if (network.connected) {
            statusText = "DISCONNECTING // " + network.name;
            network.disconnect();
            return;
        }

        if (network.known || network.security === WifiSecurityType.Open || network.security === WifiSecurityType.Owe) {
            statusText = "CONNECTING // " + network.name;
            network.connect();
            return;
        }

        if (supportsPsk(network)) {
            promptForPassword(network, "PASSWORD // " + network.name);
            return;
        }

        if (needsAdvancedConfiguration(network)) {
            statusText = "ADVANCED PROFILE REQUIRED // " + WifiSecurityType.toString(network.security);
            statusError = true;
            return;
        }

        network.connect();
    }

    function toggleWifi(): void {
        if (!system.wifiAvailable)
            return;

        system.setWifiEnabled(!system.wifiEnabled);
        statusText = system.wifiEnabled ? "DISABLING WI-FI" : "ENABLING WI-FI";
        statusError = false;
    }

    Connections {
        target: panel.system

        function onWifiNetworksChanged(): void {
            panel.selectedIndex = Math.max(0, Math.min(panel.selectedIndex, Math.max(0, panel.networks.length - 1)));
        }
    }

    DetailHero {
        id: header
        width: parent.width
        runtime: panel.runtime
        theme: panel.theme
        motion: panel.motion
        glyph: DesktopIcons.capabilityGlyph("network", {
            wifiConnected: panel.system.wifiConnected,
            networkConnected: panel.system.networkConnected
        })
        glyphFont: "Symbols Nerd Font"
        glyphColor: panel.system.networkConnected ? panel.theme.positive : panel.theme.warning
        eyebrow: "Connectivity / " + panel.system.connectivityText
        title: panel.profileEditing ? "Saved profile settings" : panel.detailView ? "Connection details" : panel.savedView ? "Saved connections" : panel.system.wifiAvailable ? "Wi-Fi" : "Network"
        detail: panel.detailView ? panel.detailName + " · " + panel.detailType : panel.savedView ? panel.savedProfiles.length + " NetworkManager profiles · VPN / Wi-Fi" : panel.system.networkConnected ? panel.system.networkName : "No active network"
        actions: [
            ShellUtilityAction {
                id: refreshHeader
                visible: !panel.profileEditing && (panel.savedView || panel.detailView)
                enabled: panel.hotspotConfirmation.length === 0
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                icon: DesktopIcons.actionGlyph("refresh")
                title: "Refresh connection details"
                shortcut: panel.runtime.shellHint("NetworkPanel.refresh")
                onActivated: panel.detailView ? panel.refreshDetails() : panel.refreshSaved()
            }
        ]
    }

    PanelStatus {
        id: statusBanner
        anchors {
            top: header.bottom
            left: parent.left
            right: parent.right
            topMargin: panel.theme.spacing2
        }
        runtime: panel.runtime
        theme: panel.theme
        motion: panel.motion
        message: panel.statusText
        idleMessage: "Browse available connections"
        phase: panel.statusError ? "error" : panel.actionUuid.length > 0 || panel.detailPending || panel.connectivityCheckBusy ? "busy" : "idle"
    }

    Item {
        id: body
        enabled: panel.hotspotConfirmation.length === 0

        anchors {
            top: statusBanner.bottom
            right: parent.right
            bottom: footer.top
            left: parent.left
            topMargin: panel.theme.spacing4
            bottomMargin: panel.theme.spacing3
        }

        ListView {
            id: networkList

            anchors.fill: parent
            visible: !panel.detailView && !panel.savedView && panel.system.wifiAvailable && panel.system.wifiEnabled && !panel.passwordPrompt
            model: panel.networks
            spacing: panel.theme.spacing2
            clip: true
            currentIndex: panel.selectedIndex
            boundsBehavior: Flickable.StopAtBounds

            delegate: ShellListRow {
                id: networkRow

                required property var modelData
                required property int index

                width: ListView.view.width
                height: Math.max(networkRow.modelData.connected ? 106 : 68, panel.theme.fontSize(networkRow.modelData.connected ? 100 : 64))
                theme: panel.theme
                motion: panel.motion
                selected: index === panel.selectedIndex
                fillColor: networkRow.modelData.connected ? panel.theme.blend(panel.theme.groupBase, panel.theme.positive, panel.theme.dark ? 0.11 : 0.07) : panel.theme.layer3

                pressedFeedback: networkPress.visualPressed

                StateLayer {
                    id: networkPress
                    theme: panel.theme
                    motion: panel.motion
                    selected: networkRow.index === panel.selectedIndex
                    cornerRadius: networkRow.cornerRadius
                    onActivated: {
                        panel.selectedIndex = networkRow.index;
                        panel.activateSelected();
                    }
                }

                Row {
                    anchors {
                        fill: parent
                        margins: panel.theme.spacing3
                    }
                    spacing: panel.theme.spacing3

                    Text {
                        width: panel.theme.fontSize(networkRow.modelData.connected ? 42 : 30)
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: networkRow.modelData.signalStrength >= 0.75 ? "󰤨" : networkRow.modelData.signalStrength >= 0.50 ? "󰤥" : networkRow.modelData.signalStrength >= 0.25 ? "󰤢" : "󰤟"
                        color: panel.theme.readableRoleColor("connectivity")
                        font.family: "Symbols Nerd Font"
                        font.pixelSize: width
                    }
                    Column {
                        width: Math.max(1, parent.width - panel.theme.fontSize(networkRow.modelData.connected ? 42 : 30) - networkTail.width - parent.spacing * 2)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2

                        Row {
                            width: parent.width
                            spacing: panel.theme.spacing2

                            MarqueeText {
                                width: parent.width - statusBadge.width - parent.spacing
                                text: networkRow.modelData.name
                                color: panel.theme.textStrong
                                font.family: panel.runtime.fontSans
                                font.pixelSize: networkRow.modelData.connected ? panel.theme.fontDetailTitle : panel.theme.fontAction
                                font.weight: networkRow.modelData.connected ? Font.DemiBold : Font.Normal
                            }

                            Text {
                                id: statusBadge
                                text: networkRow.modelData.connected ? "Connected" : (networkRow.modelData.known ? "Saved" : "")
                                color: networkRow.modelData.connected ? panel.theme.positive : panel.theme.textMuted
                                font.family: panel.runtime.fontSans
                                font.pixelSize: panel.theme.fontUtility
                                font.weight: Font.DemiBold
                            }
                        }

                        Text {
                            width: parent.width
                            text: WifiSecurityType.toString(networkRow.modelData.security) + " · " + Math.round(networkRow.modelData.signalStrength * 100) + "%"
                            color: panel.theme.textMuted
                            font.family: panel.runtime.fontMono
                            font.pixelSize: panel.theme.fontUtility
                            elide: Text.ElideRight
                        }
                    }

                    Item {
                        id: networkTail
                        width: Math.max(panel.theme.fontSize(80), networkActionHint.implicitWidth, networkStateLabel.implicitWidth)
                        height: Math.max(networkActionHint.implicitHeight, networkStateLabel.implicitHeight)
                        anchors.verticalCenter: parent.verticalCenter

                        KeyHint {
                            id: networkActionHint
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !networkRow.modelData.stateChanging
                            runtime: panel.runtime
                            theme: panel.theme
                            compact: true
                            shortcut: networkRow.selected ? panel.runtime.shellHint("NetworkPanel.connectNetwork") : ""
                            actionId: networkRow.selected ? "NetworkPanel.connect" : ""
                            label: networkRow.modelData.connected ? "Drop" : "Join"
                        }

                        Text {
                            id: networkStateLabel
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: networkRow.modelData.stateChanging
                            text: visible ? ConnectionState.toString(networkRow.modelData.state).toUpperCase() : ""
                            color: panel.theme.warning
                            font.family: panel.runtime.fontSans
                            font.pixelSize: panel.theme.fontUtility
                            font.weight: Font.DemiBold
                        }
                    }
                }

                Connections {
                    target: networkRow.modelData

                    function onConnectionFailed(reason): void {
                        if (reason === ConnectionFailReason.NoSecrets && panel.supportsPsk(networkRow.modelData)) {
                            panel.promptForPassword(networkRow.modelData, "AUTH REQUIRED // " + networkRow.modelData.name);
                            return;
                        }

                        panel.statusText = ConnectionFailReason.toString(reason).toUpperCase();
                        panel.statusError = true;
                        panel.keyboardRequested();
                    }

                    function onConnectedChanged(): void {
                        if (networkRow.modelData.connected) {
                            panel.statusText = "CONNECTED // " + networkRow.modelData.name;
                            panel.statusError = false;
                        }
                    }
                }
            }

            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        }

        ListView {
            id: savedList
            anchors.fill: parent
            visible: panel.savedView && !panel.detailView
            model: panel.savedProfiles
            currentIndex: panel.savedIndex
            spacing: panel.theme.spacing2
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

            delegate: ShellListRow {
                id: profileRow
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 68
                theme: panel.theme
                motion: panel.motion
                selected: index === panel.savedIndex

                pressedFeedback: profilePress.visualPressed

                StateLayer {
                    id: profilePress
                    theme: panel.theme
                    motion: panel.motion
                    cornerRadius: profileRow.cornerRadius
                    selected: profileRow.index === panel.savedIndex
                    onActivated: {
                        panel.savedIndex = profileRow.index;
                        panel.activateSaved();
                    }
                }

                Row {
                    anchors {
                        fill: parent
                        margins: panel.theme.spacing3
                    }
                    spacing: panel.theme.spacing3
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 76
                        text: profileRow.modelData.label
                        color: profileRow.modelData.connected ? panel.theme.positive : panel.theme.readableRoleColor("connectivity")
                        font.family: panel.runtime.fontSans
                        font.pixelSize: panel.theme.fontSize(9)
                        font.weight: Font.DemiBold
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(1, parent.width - 76 - statusLabel.width - parent.spacing * 2)
                        spacing: panel.theme.spacing1
                        Text {
                            width: parent.width
                            text: profileRow.modelData.name
                            elide: Text.ElideRight
                            color: panel.theme.textStrong
                            font.family: panel.runtime.fontSans
                            font.pixelSize: panel.theme.fontSize(12)
                            font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            text: profileRow.modelData.connected ? "ACTIVE / " + profileRow.modelData.device : profileRow.modelData.kind.toUpperCase()
                            elide: Text.ElideRight
                            color: panel.theme.textMuted
                            font.family: panel.runtime.fontMono
                            font.pixelSize: panel.theme.fontSize(9)
                        }
                    }
                    Item {
                        id: statusLabel
                        anchors.verticalCenter: parent.verticalCenter
                        width: 135
                        height: Math.max(profileAction.implicitHeight, pendingLabel.implicitHeight)

                        KeyHint {
                            id: profileAction
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: panel.actionUuid !== profileRow.modelData.uuid && profileRow.modelData.supported
                            runtime: panel.runtime
                            theme: panel.theme
                            compact: true
                            shortcut: profileRow.selected ? panel.runtime.shellHint("NetworkPanel.connectProfile") : ""
                            actionId: profileRow.selected ? "NetworkPanel.connect" : ""
                            label: profileRow.modelData.connected ? "Drop" : "Join"
                        }

                        Text {
                            id: pendingLabel
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: panel.actionUuid === profileRow.modelData.uuid || !profileRow.modelData.supported
                            text: panel.actionUuid === profileRow.modelData.uuid ? "WORKING" : "DETAILS ONLY"
                            color: panel.actionUuid === profileRow.modelData.uuid ? panel.theme.warning : panel.theme.textMuted
                            font.family: panel.runtime.fontSans
                            font.pixelSize: panel.theme.fontSize(9)
                        }
                    }
                }
            }
        }

        ListView {
            id: profileList
            anchors.fill: parent
            visible: panel.profileEditing && !panel.profileTextEditing
            model: panel.profileFields
            spacing: panel.theme.spacing2
            clip: true
            currentIndex: panel.profileFieldIndex
            delegate: ShellAction {
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 58
                theme: panel.theme
                runtime: panel.runtime
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: modelData.label + "  ·  " + (panel.profileReady ? (panel.profileDraft[modelData.key] || "None") : "Reading…")
                active: panel.profileFieldIndex === index
                enabled: panel.profileReady && !panel.profileBusy
                shortcut: panel.profileFieldIndex === index ? panel.runtime.shellHint("NetworkPanel.connect") : ""
                onActivated: {
                    panel.profileFieldIndex = index;
                    panel.editProfileField();
                }
            }
        }
        Column {
            anchors.centerIn: parent
            width: parent.width
            spacing: panel.theme.spacing3
            visible: panel.profileTextEditing
            Text {
                width: parent.width
                text: panel.profileFields[panel.profileFieldIndex]?.label || ""
                color: panel.theme.textStrong
                font.family: panel.runtime.fontSans
                font.pixelSize: panel.theme.fontSize(14)
            }
            ShellSurface {
                width: parent.width
                height: 54
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Control
                cornerRadius: panel.theme.radiusMedium
                TextInput {
                    id: profileInput
                    anchors.fill: parent
                    anchors.margins: panel.theme.spacing3
                    color: panel.theme.textStrong
                    font.family: panel.runtime.fontMono
                    font.pixelSize: panel.theme.fontSize(13)
                    maximumLength: 512
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    Keys.onPressed: event => {
                        if (event.key === panel.runtime.shellKeyCode("controls", "Escape")) {
                            if (!event.isAutoRepeat)
                                panel.finishProfileText(false);
                            event.accepted = true;
                        } else if (panel.runtime.shellMatchesHint("NetworkPanel.stageProfileText", event.key, event.modifiers)) {
                            if (!event.isAutoRepeat)
                                panel.finishProfileText(true);
                            event.accepted = true;
                        }
                    }
                }
            }
            Text {
                width: parent.width
                text: "Enter DNS addresses separated by commas. " + panel.runtime.shellHint("NetworkPanel.stageProfileText") + " stages; " + panel.runtime.shellHint("NetworkPanel.cancelProfileText") + " cancels."
                wrapMode: Text.Wrap
                color: panel.theme.textMuted
                font.family: panel.runtime.fontSans
                font.pixelSize: panel.theme.fontSize(11)
            }
        }

        ListView {
            id: detailList
            anchors.fill: parent
            visible: panel.detailView && !panel.profileEditing
            model: panel.detailRows
            spacing: panel.theme.spacing2
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            delegate: ShellSurface {
                id: detailRow
                required property var modelData
                width: ListView.view.width
                height: 52
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Control
                cornerRadius: panel.theme.radiusMedium
                Row {
                    anchors {
                        fill: parent
                        margins: panel.theme.spacing3
                    }
                    spacing: panel.theme.spacing3
                    Text {
                        width: 115
                        anchors.verticalCenter: parent.verticalCenter
                        text: detailRow.modelData.label
                        color: panel.theme.valueColor
                        font.family: panel.runtime.fontSans
                        font.pixelSize: panel.theme.fontSize(10)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(1, parent.width - 115 - parent.spacing)
                        text: detailRow.modelData.value
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        color: detailRow.modelData.label === "CONFIG STATUS" ? panel.theme.warning : panel.theme.textStrong
                        font.family: panel.runtime.fontMono
                        font.pixelSize: panel.theme.fontSize(11)
                        horizontalAlignment: Text.AlignRight
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            visible: panel.detailView && !panel.profileEditing && panel.detailRows.length === 0
            spacing: panel.theme.spacing3
            width: parent.width
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: panel.detailPending ? "READING NETWORKMANAGER…" : panel.detailError ? "CONNECTION DETAILS UNAVAILABLE" : "NO ACTIVE INTERFACE"
                color: panel.detailError ? panel.theme.readableRoleColor("critical") : panel.theme.textMuted
                font.family: panel.runtime.fontSans
                font.pixelSize: panel.theme.fontSize(10)
            }
            Text {
                width: parent.width
                text: panel.detailUuid.length ? "PROFILE  " + panel.detailUuid : "DETAILS ARE READ-ONLY"
                color: panel.theme.textMuted
                font.family: panel.runtime.fontMono
                font.pixelSize: panel.theme.fontSize(9)
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }
        }

        Column {
            anchors.centerIn: parent
            width: parent.width
            visible: panel.passwordPrompt
            spacing: panel.theme.spacing3

            Text {
                width: parent.width
                text: panel.pendingNetwork ? panel.pendingNetwork.name : ""
                horizontalAlignment: Text.AlignHCenter
                color: panel.theme.textStrong
                font.family: panel.runtime.fontSans
                font.pixelSize: panel.theme.fontSize(18)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Text {
                width: parent.width
                text: panel.pendingNetwork ? WifiSecurityType.toString(panel.pendingNetwork.security).toUpperCase() : ""
                horizontalAlignment: Text.AlignHCenter
                color: panel.theme.textMuted
                font.family: panel.runtime.fontSans
                font.pixelSize: panel.theme.fontSize(9)
                font.letterSpacing: 1
            }

            ShellSurface {
                width: parent.width
                height: 50
                theme: panel.theme
                motion: panel.motion
                surfaceLayer: ShellSurface.Group
                cornerRadius: theme.radiusMedium
                outlined: passwordInput.activeFocus
                borderColor: passwordInput.activeFocus ? theme.focusColor : theme.subtleBorder

                TextInput {
                    id: passwordInput

                    anchors {
                        fill: parent
                        leftMargin: panel.theme.spacing4
                        rightMargin: panel.theme.spacing4
                    }

                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "●"
                    inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    color: panel.theme.textStrong
                    selectionColor: panel.theme.selectionFill
                    selectedTextColor: panel.theme.textStrong
                    font.family: panel.runtime.fontSans
                    font.pixelSize: panel.theme.fontSize(15)
                    clip: true

                    onTextEdited: panel.password = text

                    Keys.onPressed: event => {
                        if (event.key === panel.runtime.shellKeyCode("controls", "Escape")) {
                            if (!event.isAutoRepeat)
                                panel.cancelPassword();
                            event.accepted = true;
                        } else if (event.key === panel.runtime.shellKeyCode("controls", "Return") || event.key === panel.runtime.shellKeyCode("controls", "Enter")) {
                            panel.submitPassword();
                            event.accepted = true;
                        }
                    }

                    Connections {
                        target: panel

                        function onPasswordChanged(): void {
                            if (passwordInput.text !== panel.password)
                                passwordInput.text = panel.password;
                        }
                    }
                }
            }

            KeyHintStrip {
                width: parent.width
                runtime: panel.runtime
                theme: panel.theme
                hints: [
                    {
                        shortcut: panel.runtime.shellHint("NetworkPanel.passwordSubmit"),
                        label: "Connect"
                    },
                    {
                        shortcut: panel.runtime.shellHint("NetworkPanel.passwordCancel"),
                        label: "Cancel"
                    }
                ]
            }
        }

        ConnectivityUnavailableCard {
            id: emptyState
            anchors {
                top: parent.top
                left: parent.left
                right: parent.right
            }
            visible: !panel.detailView && !panel.savedView && !panel.system.wifiAvailable && !panel.passwordPrompt
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            statusText: panel.system.networkConnected ? "WIRED CONNECTION" : "NO ACTIVE CONNECTION"
            statusColor: panel.theme.readableRoleColor(panel.system.networkConnected ? "positive" : "warning")
            heading: panel.system.networkName
            description: "No Wi-Fi adapter is available on this host."
        }

        Text {
            anchors.centerIn: parent
            visible: !panel.detailView && !panel.savedView && panel.system.wifiAvailable && !panel.system.wifiEnabled && !panel.passwordPrompt
            width: parent.width
            text: panel.system.wifiHardwareEnabled ? "Wi-Fi radio disabled" : "Wi-Fi disabled by hardware"
            horizontalAlignment: Text.AlignHCenter
            color: panel.system.wifiHardwareEnabled ? panel.theme.warning : panel.theme.critical
            font.family: panel.runtime.fontSans
            font.pixelSize: panel.theme.fontSize(10)
            font.letterSpacing: 0.8
        }
    }

    ShellSurface {
        z: 10
        anchors.fill: body
        visible: panel.shareText.length > 0
        theme: panel.theme
        motion: panel.motion
        surfaceLayer: ShellSurface.Group
        cornerRadius: panel.theme.radiusLarge
        fillColor: "white"
        // Monochrome data is deliberate here: scannable QR contrast must not
        // be reduced by a user's translucent or chromatic shell theme.
        Text {
            anchors.fill: parent
            anchors.margins: panel.theme.spacing3
            text: panel.shareText
            color: "black"
            textFormat: Text.PlainText
            font.family: panel.runtime.fontMono
            font.pixelSize: Math.max(7, Math.min(panel.theme.fontSize(10), (width / Math.max(1, panel.shareText.split("\n").reduce((width, line) => Math.max(width, line.length), 0))) * 1.4))
            wrapMode: Text.NoWrap
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            clip: true
            Accessible.name: "Wi-Fi sharing QR and credentials; hidden when closed"
        }
    }

    Column {
        id: footer

        anchors {
            right: parent.right
            bottom: parent.bottom
            left: parent.left
        }
        spacing: panel.theme.spacing2

        Row {
            id: networkUtilities
            width: parent.width
            spacing: panel.theme.spacing2
            visible: !panel.profileEditing && !panel.passwordPrompt
            readonly property real widthScale: Math.max(1, width - spacing * 3) / Math.max(1, wifiShareAction.implicitWidth + hotspotAction.implicitWidth + connectivityCheckAction.implicitWidth + networkEditorAction.implicitWidth)
            height: Math.max(panel.theme.minActionTarget, wifiShareAction.implicitHeight, hotspotAction.implicitHeight, connectivityCheckAction.implicitHeight, networkEditorAction.implicitHeight)

            ShellAction {
                id: wifiShareAction
                width: Math.max(1, implicitWidth * networkUtilities.widthScale)
                height: networkUtilities.height
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: panel.shareText.length > 0 ? "Hide Wi-Fi QR" : "Share Wi-Fi QR"
                icon: "󰒖"
                actionId: "NetworkPanel.shareWifi"
                active: panel.shareText.length > 0
                enabled: panel.hotspotConfirmation.length === 0 && (panel.shareText.length > 0 || panel.shareAvailable && !wifiShare.running)
                onActivated: panel.revealWifi()
            }
            ShellAction {
                id: hotspotAction
                width: Math.max(1, implicitWidth * networkUtilities.widthScale)
                height: networkUtilities.height
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: hotspotOperation.running ? "Starting hotspot…" : "Start hotspot"
                icon: "󰤨"
                actionId: "NetworkPanel.hotspot"
                enabled: panel.hotspotAvailable && panel.hotspotConfirmation.length === 0
                onActivated: panel.requestHotspot()
            }
            ShellAction {
                id: connectivityCheckAction
                width: Math.max(1, implicitWidth * networkUtilities.widthScale)
                height: networkUtilities.height
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: "Check connectivity"
                icon: DesktopIcons.actionGlyph("refresh")
                actionId: "NetworkPanel.checkConnectivity"
                enabled: panel.canCheckConnectivity && panel.hotspotConfirmation.length === 0
                onActivated: panel.checkConnectivity()
            }
            ShellAction {
                id: networkEditorAction
                width: Math.max(1, implicitWidth * networkUtilities.widthScale)
                height: networkUtilities.height
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                icon: DesktopIcons.actionGlyph("settings")
                title: "Advanced"
                actionId: "NetworkPanel.advanced"
                enabled: panel.hotspotConfirmation.length === 0 && panel.runtime.networkConnectionEditor.length > 0
                onActivated: Quickshell.execDetached([panel.runtime.networkConnectionEditor])
            }
        }
        ShellAction {
            id: hotspotConfirmAction
            visible: panel.hotspotConfirmation.length > 0
            width: parent.width
            height: Math.max(40, implicitHeight)
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            compact: true
            horizontalCompact: true
            title: "Confirm hotspot"
            icon: DesktopIcons.actionGlyph("confirm")
            actionId: "NetworkPanel.confirmHotspot"
            onActivated: panel.confirmHotspot()
        }
        ShellAction {
            id: hotspotCancelAction
            visible: panel.hotspotConfirmation.length > 0
            width: parent.width
            height: Math.max(40, implicitHeight)
            runtime: panel.runtime
            theme: panel.theme
            motion: panel.motion
            compact: true
            horizontalCompact: true
            title: "Cancel hotspot request"
            icon: DesktopIcons.actionGlyph("cancel")
            actionId: "NetworkPanel.cancelHotspot"
            onActivated: panel.cancelHotspot()
        }

        Row {
            width: parent.width
            spacing: panel.theme.spacing2
            visible: panel.profileEditing || (panel.detailView && panel.profileEditable)
            ShellAction {
                width: Math.min(parent.width - (panel.profileEditing ? discardProfile.width + parent.spacing : 0), implicitWidth)
                height: 40
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                icon: DesktopIcons.actionGlyph(panel.profileEditing ? "confirm" : "edit")
                title: panel.profileEditing ? "Save changes" : "Edit saved profile"
                shortcut: panel.runtime.shellHint(panel.profileEditing ? "NetworkPanel.saveProfile" : "NetworkPanel.editProfile")
                enabled: panel.hotspotConfirmation.length === 0 && !panel.profileBusy && (!panel.profileEditing || panel.profileReady && !panel.profileTextEditing)
                onActivated: panel.profileEditing ? panel.saveProfile() : panel.openProfileEditor()
            }
            ShellAction {
                id: discardProfile
                visible: panel.profileEditing
                width: implicitWidth
                height: 40
                runtime: panel.runtime
                theme: panel.theme
                motion: panel.motion
                compact: true
                horizontalCompact: true
                title: "Back · discard unsaved"
                icon: DesktopIcons.actionGlyph("revert")
                shortcut: panel.runtime.shellHint("NetworkPanel.passwordCancel")
                enabled: panel.hotspotConfirmation.length === 0
                onActivated: panel.closeProfileEditor()
            }
        }

        Row {
            id: networkActions
            visible: !panel.profileEditing && !panel.passwordPrompt && panel.hotspotConfirmation.length === 0
            width: parent.width
            spacing: panel.theme.spacing2
            height: networkUtilities.height

            Repeater {
                model: [
                    {
                        id: "NetworkPanel.toggleWifi",
                        title: panel.system.wifiEnabled ? "Wi-Fi off" : "Wi-Fi on",
                        icon: panel.system.wifiEnabled ? "󰤭" : "󰖪",
                        available: panel.system.wifiAvailable && !panel.savedView && !panel.detailView
                    },
                    {
                        id: "NetworkPanel.saved",
                        title: panel.savedView ? "Scan networks" : "Saved",
                        icon: "󰋺",
                        available: !panel.detailView
                    },
                    {
                        id: "NetworkPanel.connect",
                        title: panel.savedView ? panel.savedSelected?.connected ? "Disconnect" : "Connect" : panel.selectedNetwork()?.connected ? "Disconnect" : "Connect",
                        icon: "󰈁",
                        available: !panel.detailView && panel.selectedItemsAvailable && (!panel.savedView || panel.savedSelected?.supported === true) && !panel.actionBusy
                    },
                    {
                        id: "NetworkPanel.detail",
                        title: panel.detailView ? "Back" : "Details",
                        icon: panel.detailView ? "󰅌" : "󰋼",
                        available: true
                    }
                ]
                delegate: ShellAction {
                    required property var modelData
                    width: Math.max(1, (networkActions.width - networkActions.spacing * 3) / 4)
                    height: networkActions.height
                    runtime: panel.runtime
                    theme: panel.theme
                    motion: panel.motion
                    compact: true
                    horizontalCompact: true
                    icon: modelData.icon
                    title: modelData.title
                    actionId: modelData.id
                    enabled: modelData.available
                    onActivated: {
                        if (modelData.id === "NetworkPanel.toggleWifi")
                            panel.toggleWifi();
                        else if (modelData.id === "NetworkPanel.saved")
                            panel.toggleSavedView();
                        else if (modelData.id === "NetworkPanel.connect")
                            panel.activateSelected();
                        else if (modelData.id === "NetworkPanel.detail")
                            panel.toggleDetailView();
                    }
                }
            }
        }

        KeyHintStrip {
            width: parent.width
            runtime: panel.runtime
            theme: panel.theme
            ownerRoot: panel
            visible: !panel.profileEditing && panel.hotspotConfirmation.length === 0 && presentedHints.length > 0
            hints: [
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.select"),
                    label: "Select",
                    visible: !panel.detailView && (panel.savedView || panel.system.wifiAvailable)
                },
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.connect"),
                    actionId: "NetworkPanel.connect",
                    label: "Connect",
                    visible: !panel.detailView && (panel.savedView || panel.system.wifiAvailable)
                },
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.toggleWifi"),
                    actionId: "NetworkPanel.toggleWifi",
                    label: "Wi-Fi",
                    visible: !panel.detailView && !panel.savedView && panel.system.wifiAvailable
                },
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.saved"),
                    actionId: "NetworkPanel.saved",
                    label: panel.savedView ? "Scan" : "Saved",
                    visible: !panel.detailView
                },
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.listScroll"),
                    label: "Scroll",
                    visible: panel.detailView
                },
                {
                    shortcut: panel.runtime.shellHint("NetworkPanel.advanced"),
                    actionId: "NetworkPanel.advanced",
                    label: "Advanced"
                }
            ]
        }
    }
}
