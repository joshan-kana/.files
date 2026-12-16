pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons
import "KeyboardShortcutMap.js" as ShortcutMap

Item {
    id: window
    Keys.onPressed: event => {
        if (!keySink.activeFocus)
            window.handleNavigation(event);
    }
    // Pre-constructed content hosted by the single permanent modal layer.
    property var screen: null

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion

    property bool open: false
    property bool closing: false
    property string query: ""
    property bool helpOpen: false
    readonly property var sections: buildSections(query)
    readonly property int filteredBindingCount: countBindings(sections)
    readonly property var filteredBindings: open && view === "keyboard" ? flattenBindings(sections) : []
    readonly property var preparedIndex: open && view === "keyboard" ? ShortcutMap.buildIndex(keyboardProfile, runtime.keybindings) : ({
            desktop: [],
            firmware: []
        })
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config"
    readonly property string view: preferences.value("view")
    onViewChanged: {
        previewHoveredKey = "";
        verticalColumnX = NaN;
        if (view === "keyboard")
            Qt.callLater(window.restoreCamera);
    }
    readonly property string requestedBoardId: preferences.value("keyboard")
    readonly property var builtInProfile: parseProfile(builtInBoard.text())
    readonly property var installedBoards: {
        const profiles = parseBoardIndex(boardIndex.text());
        if (builtInProfile.keys.length && !profiles.some(item => item.id === "us-ansi"))
            profiles.push({
                id: "us-ansi",
                name: builtInProfile.name,
                short: builtInProfile.short || "US"
            });
        return profiles.sort((a, b) => a.name.localeCompare(b.name));
    }
    readonly property var loadedBoardProfile: parseProfile(boardFile.text())
    property bool builtInFallback: false
    property var keyboardProfile: ({
            keys: [],
            layers: []
        })
    readonly property string boardId: keyboardProfile.id || requestedBoardId
    readonly property bool boardLoading: keyboardProfile.id !== requestedBoardId
    onRequestedBoardIdChanged: builtInFallback = false
    onBuiltInProfileChanged: if (builtInFallback)
        activateLoadedBoard()
    readonly property var keyboardMatches: open && view === "keyboard" ? ShortcutMap.matches(keyboardProfile, filteredBindings, modifierFilter, layerIndex) : ({})
    readonly property var searchResults: open && view === "keyboard" && query.trim().length > 0 ? ShortcutMap.search(preparedIndex, query, modifierFilter) : []
    property int searchIndex: 0
    property string selectedEncoder: ""
    property real zoomPercent: 100
    property real lastMagnification: 200
    property string hoveredKey: ""
    property string previewHoveredKey: ""
    property point lastHoverPosition: Qt.point(-1, -1)
    property point blockedHoverPosition: Qt.point(-1, -1)
    property bool hoverBlocked: false
    property bool restoringCamera: false
    property real verticalColumnX: NaN
    readonly property real maximumZoom: 1600
    onZoomPercentChanged: {
        if (zoomPercent > 100)
            lastMagnification = zoomPercent;
        if (!restoringCamera && open && view === "keyboard")
            cameraSaveDelay.restart();
    }
    onSelectedKeyChanged: {
        verticalColumnX = NaN;
        if (!restoringCamera && open && view === "keyboard")
            cameraSaveDelay.restart();
    }
    onLayerIndexChanged: {
        verticalColumnX = NaN;
        if (!restoringCamera && open && view === "keyboard")
            cameraSaveDelay.restart();
    }
    readonly property bool listOverflow: view === "list" && flick.contentHeight > flick.height + 1
    readonly property bool resultOverflow: view === "keyboard" && search.activeFocus && searchList.contentHeight > searchList.height + 1
    readonly property bool detailsOverflow: view === "keyboard" && !query.trim().length && detailsViewport.contentHeight > detailsViewport.height + 1
    onSearchResultsChanged: searchIndex = Math.max(0, Math.min(searchIndex, searchResults.length - 1))
    onQueryChanged: previewHoveredKey = ""
    readonly property string inspectedKey: hoveredKey || previewHoveredKey || selectedKey
    readonly property string detailsKey: hoveredKey || selectedKey
    readonly property var inspectedAssignment: ShortcutMap.effectiveKey(keyboardProfile, layerIndex, inspectedKey)
    onKeyboardProfileChanged: {
        searchIndex = 0;
        selectedEncoder = "";
        previewHoveredKey = "";
        verticalColumnX = NaN;
    }
    property string modifierFilter: "all"
    onModifierFilterChanged: searchIndex = 0
    property int layerIndex: 0
    property string selectedKey: ""

    PreferenceStore {
        id: preferences
        category: "ShortcutCheatsheet"
        defaults: ({
                view: "list",
                keyboard: "us-ansi",
                cameraStates: ({})
            })
        validators: ({
                view: value => value === "list" || value === "keyboard",
                keyboard: value => typeof value === "string" && /^[a-z0-9][a-z0-9-]*$/.test(value),
                cameraStates: value => value !== null && typeof value === "object" && !Array.isArray(value) && Object.keys(value).length <= 64 && Object.entries(value).every(([name, state]) => /^[a-z0-9][a-z0-9-]*$/.test(name) && state && Number.isFinite(state.zoom) && state.zoom >= 100 && state.zoom <= 1600 && Number.isFinite(state.previousZoom ?? 200) && (state.previousZoom ?? 200) > 100 && (state.previousZoom ?? 200) <= 1600 && Number.isFinite(state.x) && state.x >= 0 && state.x <= 1 && Number.isFinite(state.y) && state.y >= 0 && state.y <= 1 && Number.isInteger(state.layer) && state.layer >= 0 && state.layer <= 63 && typeof state.key === "string" && state.key.length < 80)
            })
    }

    FileView {
        id: builtInBoard
        path: window.runtime.keyboardPreset
        printErrors: false
    }

    FileView {
        id: boardIndex
        path: window.configHome + "/desktop-shell/keyboards/index.json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
    }

    FileView {
        id: boardFile
        path: window.configHome + "/desktop-shell/keyboards/" + window.requestedBoardId + ".json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            window.builtInFallback = window.requestedBoardId === "us-ansi" && (!window.loadedBoardProfile.keys.length || window.loadedBoardProfile.id !== "us-ansi");
            window.activateLoadedBoard();
        }
        onLoadFailed: {
            window.builtInFallback = window.requestedBoardId === "us-ansi";
            window.activateLoadedBoard();
        }
        printErrors: false
    }

    function activateLoadedBoard(): void {
        const profile = builtInFallback ? builtInProfile : loadedBoardProfile;
        if (!profile.keys.length || profile.id !== requestedBoardId || profile === keyboardProfile)
            return;
        cameraSaveDelay.stop();
        keyboardProfile = profile;
        restoreCamera(profile.id);
    }

    function flattenBindings(groups: var): var {
        const result = [];
        for (const group of groups)
            for (const binding of group.items)
                result.push(binding);
        return result;
    }

    function parseBoardIndex(raw: string): var {
        try {
            const parsed = JSON.parse(raw);
            if (Array.isArray(parsed.profiles))
                return parsed.profiles.filter(item => /^[a-z0-9][a-z0-9-]*$/.test(item.id) && typeof item.name === "string");
        } catch (_) {}
        return [];
    }

    function parseProfile(raw: string): var {
        const empty = {
            keys: [],
            layers: []
        };
        try {
            const parsed = JSON.parse(raw);
            if (parsed.version !== 1 || !Array.isArray(parsed.keys) || !Array.isArray(parsed.layers) || parsed.keys.length < 1 || parsed.keys.length > 256 || parsed.layers.length > 64)
                return empty;
            const ids = {};
            for (const key of parsed.keys) {
                if (typeof key.id !== "string" || ids[key.id] || ![key.x, key.y, key.w, key.h, key.angle ?? 0].every(Number.isFinite) || key.w <= 0 || key.h <= 0 || key.w > 100 || key.h > 100)
                    return empty;
                ids[key.id] = true;
            }
            return parsed;
        } catch (_) {
            return empty;
        }
    }

    function cycleModifier(): void {
        const values = ["all", "main", "meh", "shift"];
        modifierFilter = values[(values.indexOf(modifierFilter) + 1) % values.length];
    }

    function previewBindings(): var {
        const result = [];
        for (const key of keyboardProfile.keys) {
            for (const binding of keyboardMatches[key.id] || []) {
                result.push({
                    key: binding.key,
                    description: binding.description,
                    physicalId: key.id
                });
                if (result.length === 6)
                    return result;
            }
        }
        return result;
    }

    function resultLayerName(result: var): string {
        const name = keyboardProfile.layers[result.layer]?.name || "Layer " + result.layer;
        const availability = result.availableLayers.length;
        return name + " · " + (result.keyLabel || result.physicalId) + (availability ? " · inherited on " + availability + " other layer" + (availability === 1 ? "" : "s") : "");
    }

    function preferKeyboardInspection(): void {
        const pointer = mapPointer.hovered ? mapPointer.point.scenePosition : lastHoverPosition;
        blockedHoverPosition = pointer;
        hoverBlocked = true;
        hoveredKey = "";
    }

    function jumpToResult(index: int): void {
        const result = searchResults[index];
        if (!result)
            return;
        searchIndex = index;
        layerIndex = result.layer;
        preferKeyboardInspection();
        selectedKey = result.physicalId;
        selectedEncoder = result.kind === "encoder" ? result.description + ": " + result.key : "";
        if (result.physicalId) {
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(result.physicalId);
        }
        keySink.forceActiveFocus();
    }

    function setLayer(next: int): void {
        if (!Number.isInteger(next) || next < 0 || next >= keyboardProfile.layers.length)
            return;
        layerIndex = next;
        selectedKey = "";
        selectedEncoder = "";
    }

    function changeLayer(delta: int): void {
        const count = keyboardProfile.layers.length;
        if (count)
            setLayer((layerIndex + delta + count) % count);
    }

    // Focal coordinates are normalized so resizing and reopening preserve the view.
    function cameraState(): var {
        return {
            zoom: zoomPercent,
            previousZoom: lastMagnification,
            x: Math.max(0, Math.min(1, (mapViewport.contentX + mapViewport.width / 2) / Math.max(1, mapViewport.contentWidth))),
            y: Math.max(0, Math.min(1, (mapViewport.contentY + mapViewport.height / 2) / Math.max(1, mapViewport.contentHeight))),
            layer: layerIndex,
            key: selectedKey
        };
    }

    function saveCamera(): void {
        if (restoringCamera || !keyboardProfile.keys.length || !mapViewport.activeMap)
            return;
        const states = Object.assign({}, preferences.value("cameraStates"));
        states[boardId] = cameraState();
        preferences.set("cameraStates", states);
    }

    function restoreCamera(profileId = ""): void {
        const id = profileId || boardId;
        if (!keyboardProfile.keys.length || keyboardProfile.id !== id)
            return;
        restoringCamera = true;
        const profile = keyboardProfile;
        const state = preferences.value("cameraStates")[id];
        zoomPercent = state?.zoom ?? 100;
        lastMagnification = state?.previousZoom ?? (zoomPercent > 100 ? zoomPercent : 200);
        layerIndex = Math.min(state?.layer ?? 0, Math.max(0, keyboardProfile.layers.length - 1));
        selectedKey = keyboardProfile.keys.some(key => key.id === state?.key) ? state.key : "";
        hoveredKey = "";
        Qt.callLater(() => {
            if (window.keyboardProfile !== profile)
                return;
            if (state) {
                mapViewport.contentX = Math.max(0, Math.min(mapViewport.contentWidth - mapViewport.width, state.x * mapViewport.contentWidth - mapViewport.width / 2));
                mapViewport.contentY = Math.max(0, Math.min(mapViewport.contentHeight - mapViewport.height, state.y * mapViewport.contentHeight - mapViewport.height / 2));
            }
            restoringCamera = false;
        });
    }

    function setZoom(value: real, anchorX = -1, anchorY = -1): void {
        const map = mapViewport.activeMap;
        const next = Math.max(100, Math.min(maximumZoom, value));
        if (!Number.isFinite(next) || next === zoomPercent)
            return;
        const x = anchorX < 0 ? mapViewport.width / 2 : anchorX;
        const y = anchorY < 0 ? mapViewport.height / 2 : anchorY;
        const pointX = map ? (mapViewport.contentX + x - map.offsetX) / map.keyScale : 0;
        const pointY = map ? (mapViewport.contentY + y - map.offsetY) / map.keyScale : 0;
        zoomPercent = next;
        if (!map)
            return;
        mapViewport.contentX = Math.max(0, Math.min(mapViewport.contentWidth - mapViewport.width, pointX * map.keyScale + map.offsetX - x));
        mapViewport.contentY = Math.max(0, Math.min(mapViewport.contentHeight - mapViewport.height, pointY * map.keyScale + map.offsetY - y));
        cameraSaveDelay.restart();
    }

    function zoomAtSelection(value: real): void {
        const map = mapViewport.activeMap;
        const key = keyboardProfile.keys.find(item => item.id === selectedKey);
        if (!map || !key) {
            setZoom(value);
            return;
        }
        const x = map.offsetX + (key.x + key.w / 2 - map.bounds.x) * map.keyScale - mapViewport.contentX;
        const y = map.offsetY + (key.y + key.h / 2 - map.bounds.y) * map.keyScale - mapViewport.contentY;
        setZoom(value, Math.max(0, Math.min(mapViewport.width, x)), Math.max(0, Math.min(mapViewport.height, y)));
    }

    function selectNearestVisibleKey(): void {
        const map = mapViewport.activeMap;
        if (!map || zoomPercent <= 100 || !keyboardProfile.keys.length)
            return;
        const x = mapViewport.contentX + mapViewport.width / 2;
        const y = mapViewport.contentY + mapViewport.height / 2;
        const current = keyboardProfile.keys.find(key => key.id === selectedKey);
        const visible = key => {
            const cx = map.offsetX + (key.x + key.w / 2 - map.bounds.x) * map.keyScale;
            const cy = map.offsetY + (key.y + key.h / 2 - map.bounds.y) * map.keyScale;
            return cx >= mapViewport.contentX && cx <= mapViewport.contentX + mapViewport.width && cy >= mapViewport.contentY && cy <= mapViewport.contentY + mapViewport.height;
        };
        if (current && visible(current))
            return;
        let nearest = null;
        let distance = Infinity;
        for (const key of keyboardProfile.keys) {
            if (!visible(key))
                continue;
            const dx = map.offsetX + (key.x + key.w / 2 - map.bounds.x) * map.keyScale - x;
            const dy = map.offsetY + (key.y + key.h / 2 - map.bounds.y) * map.keyScale - y;
            if (dx * dx + dy * dy < distance) {
                nearest = key;
                distance = dx * dx + dy * dy;
            }
        }
        if (nearest)
            selectedKey = nearest.id;
    }

    function panCamera(dx: real, dy: real): void {
        preferKeyboardInspection();
        mapViewport.contentX = Math.max(0, Math.min(mapViewport.contentWidth - mapViewport.width, mapViewport.contentX + dx));
        mapViewport.contentY = Math.max(0, Math.min(mapViewport.contentHeight - mapViewport.height, mapViewport.contentY + dy));
        selectNearestVisibleKey();
        cameraSaveDelay.restart();
    }

    function nextBoard(): void {
        if (!installedBoards.length)
            return;
        cameraSaveDelay.stop();
        saveCamera();
        const current = installedBoards.findIndex(board => board.id === requestedBoardId);
        preferences.set("keyboard", installedBoards[(current + 1) % installedBoards.length].id);
        hoveredKey = "";
    }

    function moveSelection(direction: string): void {
        const keys = keyboardProfile.keys;
        if (!keys.length)
            return;
        preferKeyboardInspection();
        const selected = keys.find(key => key.id === selectedKey);
        if (!selected) {
            selectedKey = keys[0].id;
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(selectedKey);
            return;
        }
        const sx = selected.x + selected.w / 2;
        const sy = selected.y + selected.h / 2;
        const vertical = direction === "up" || direction === "down";
        const column = vertical && Number.isFinite(verticalColumnX) ? verticalColumnX : sx;
        if (!vertical)
            verticalColumnX = NaN;
        let next = null;
        let best = Infinity;
        for (const key of keys) {
            const cx = key.x + key.w / 2;
            const dx = cx - sx;
            const dy = key.y + key.h / 2 - sy;
            const along = (direction === "right" ? dx : direction === "left" ? -dx : direction === "down" ? dy : -dy);
            if (along <= 0.05)
                continue;
            const angle = (key.angle || 0) * Math.PI / 180;
            const halfWidth = (Math.abs(Math.cos(angle)) * key.w + Math.abs(Math.sin(angle)) * key.h) / 2;
            const across = vertical ? Math.max(0, Math.abs(cx - column) - halfWidth) : dy;
            if (vertical && along < Math.min(selected.h, key.h) / 2 && across > 0)
                continue;
            const distance = along * along + across * across * (vertical ? 4 : 2) + (vertical ? (cx - column) * (cx - column) * 0.01 : 0);
            if (distance < best) {
                best = distance;
                next = key;
            }
        }
        if (next) {
            selectedKey = next.id;
            verticalColumnX = vertical ? column : NaN;
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(next.id);
        }
    }

    visible: open || closing

    anchors.fill: parent

    Timer {
        id: cameraSaveDelay
        interval: 600
        repeat: false
        onTriggered: window.saveCamera()
    }

    Timer {
        id: closeTimer
        interval: window.motion.normal + (window.motion.enabled ? 24 : 0)
        onTriggered: window.closing = false
    }

    function buildSections(searchQuery: string): var {
        const groups = [];
        const byName = {};
        const normalized = (searchQuery || "").trim().toLowerCase();

        for (const binding of runtime.keybindings || []) {
            const section = String(binding.section || "");
            if (!ShortcutMap.queryMatches(binding, normalized))
                continue;

            if (!byName[section]) {
                const group = {
                    title: section,
                    items: []
                };
                byName[section] = group;
                groups.push(group);
            }
            byName[section].items.push(binding);
        }

        return groups;
    }

    function sectionRole(section: string): string {
        switch (section.toLowerCase()) {
        case "apps":
            return "connectivity";
        case "audio & media":
            return "media";
        case "launchers":
            return "resources";
        case "workspaces":
            return "workspace";
        case "utilities":
            return "capture";
        case "windows":
            return "display";
        default:
            return "positive";
        }
    }

    function countBindings(groups: var): int {
        let count = 0;
        for (const group of groups || [])
            count += group.items.length;
        return count;
    }

    function handleNavigation(event: var): void {
        const matches = action => window.runtime.shellMatchesHint(action, event.key, event.modifiers);
        const pageUp = matches("ShortcutCheatsheet.pageUp");
        const pageDown = matches("ShortcutCheatsheet.pageDown");
        const halfPageUp = matches("ShortcutCheatsheet.halfPageUp");
        const halfPageDown = matches("ShortcutCheatsheet.halfPageDown");
        const back = matches(helpOpen || search.activeFocus ? "ShortcutCheatsheet.back" : "ShortcutCheatsheet.close");
        if (back) {
            if (!event.isAutoRepeat) {
                if (helpOpen)
                    helpOpen = false;
                else if (search.activeFocus)
                    keySink.forceActiveFocus();
                else
                    window.hide();
            }
            event.accepted = true;
        } else if ((helpOpen || !search.activeFocus) && matches("HubTabs.help")) {
            if (!event.isAutoRepeat)
                helpPress.trigger();
            event.accepted = true;
        } else if (helpOpen) {
            event.accepted = true;
        } else if (view === "keyboard" && search.activeFocus && query.trim() && (window.runtime.shellNavigates("help", "up", event.key, "arrows", event.modifiers) || window.runtime.shellNavigates("help", "down", event.key, "arrows", event.modifiers))) {
            const down = window.runtime.shellNavigates("help", "down", event.key, "arrows", event.modifiers);
            if (searchResults.length) {
                searchIndex = Math.max(0, Math.min(searchResults.length - 1, searchIndex + (down ? 1 : -1)));
                searchList.positionViewAtIndex(searchIndex, ListView.Contain);
            }
            event.accepted = true;
        } else if (view === "keyboard" && search.activeFocus && query.trim() && matches("ShortcutCheatsheet.locate")) {
            if (!event.isAutoRepeat) {
                if (searchList.currentItem)
                    searchList.activateSelected();
                else
                    jumpToResult(searchIndex);
            }
            event.accepted = true;
        } else if (view === "keyboard" && search.activeFocus && resultOverflow && (pageUp || pageDown)) {
            searchIndex = Math.max(0, Math.min(searchResults.length - 1, searchIndex + (pageDown ? 1 : -1) * Math.max(1, Math.floor(searchList.height / window.theme.minActionTarget))));
            searchList.positionViewAtIndex(searchIndex, ListView.Contain);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && detailsOverflow && (pageUp || pageDown || halfPageUp || halfPageDown)) {
            const owner = detailsViewport;
            const delta = (pageDown || halfPageDown ? 1 : -1) * owner.height * 0.8;
            owner.contentY = Math.max(0, Math.min(owner.contentHeight - owner.height, owner.contentY + delta));
            event.accepted = true;
        } else if (matches("ShortcutCheatsheet.navigate")) {
            if (!event.isAutoRepeat) {
                if (search.activeFocus)
                    keySink.forceActiveFocus();
                else
                    search.forceActiveFocus();
            }
            event.accepted = true;
        } else if (!search.activeFocus && matches("ShortcutCheatsheet.search")) {
            if (!event.isAutoRepeat)
                search.forceActiveFocus();
            event.accepted = true;
        } else if (!search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.viewList", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                listAction.trigger();
            event.accepted = true;
        } else if (!search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.viewKeyboard", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                keyboardAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.zoomEdit", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                zoomNumber.beginEdit();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.zoomFit", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                zoomFit.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.zoomIn", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                zoomIn.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.zoomOut", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                zoomOut.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && (window.runtime.shellMatchesHint("ShortcutCheatsheet.panLeft", event.key, event.modifiers) || window.runtime.shellMatchesHint("ShortcutCheatsheet.panArrowLeft", event.key, event.modifiers))) {
            panCamera(-window.theme.minActionTarget, 0);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && (window.runtime.shellMatchesHint("ShortcutCheatsheet.panRight", event.key, event.modifiers) || window.runtime.shellMatchesHint("ShortcutCheatsheet.panArrowRight", event.key, event.modifiers))) {
            panCamera(window.theme.minActionTarget, 0);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && (window.runtime.shellMatchesHint("ShortcutCheatsheet.panUp", event.key, event.modifiers) || window.runtime.shellMatchesHint("ShortcutCheatsheet.panArrowUp", event.key, event.modifiers))) {
            panCamera(0, -window.theme.minActionTarget);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && (window.runtime.shellMatchesHint("ShortcutCheatsheet.panDown", event.key, event.modifiers) || window.runtime.shellMatchesHint("ShortcutCheatsheet.panArrowDown", event.key, event.modifiers))) {
            panCamera(0, window.theme.minActionTarget);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.layerSet", event.key, event.modifiers)) {
            if (!event.isAutoRepeat && layerActions.visible)
                layerNumber.beginEdit();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.board", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                boardAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.modifiers", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                modifierAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.layerPrevious", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                layerBack.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.layerNext", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                layerForward.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "left", event.key, "all", event.modifiers)) {
            moveSelection("left");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "right", event.key, "all", event.modifiers)) {
            moveSelection("right");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "up", event.key, "all", event.modifiers)) {
            moveSelection("up");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "down", event.key, "all", event.modifiers)) {
            moveSelection("down");
            event.accepted = true;
        } else if (view === "list" && window.runtime.shellNavigates("help", "up", event.key, search.activeFocus ? "arrows" : "all", event.modifiers)) {
            flick.contentY = Math.max(0, flick.contentY - 72);
            event.accepted = true;
        } else if (view === "list" && window.runtime.shellNavigates("help", "down", event.key, search.activeFocus ? "arrows" : "all", event.modifiers)) {
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + 72);
            event.accepted = true;
        } else if (view === "list" && (pageUp || (!search.activeFocus && halfPageUp))) {
            flick.contentY = Math.max(0, flick.contentY - flick.height * (halfPageUp ? 0.5 : 0.8));
            event.accepted = true;
        } else if (view === "list" && (pageDown || (!search.activeFocus && halfPageDown))) {
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + flick.height * (halfPageDown ? 0.5 : 0.8));
            event.accepted = true;
        }
    }

    function show(): void {
        closeTimer.stop();
        open = true;
        closing = false;
        previewHoveredKey = "";
        search.text = "";
        flick.contentY = 0;
        keySink.forceActiveFocus();
        if (view === "keyboard")
            Qt.callLater(window.restoreCamera);
    }

    function hide(): void {
        if (!open)
            return;
        cameraSaveDelay.stop();
        previewHoveredKey = "";
        saveCamera();

        // Keep the Wayland surface alive throughout the exit animation.
        // Dropping open before raising closing transiently made visible false.
        closing = motion.enabled;
        open = false;
        helpOpen = false;
        if (closing)
            closeTimer.restart();
    }

    function toggle(): void {
        if (open)
            hide();
        else
            show();
    }

    Rectangle {
        anchors.fill: parent
        color: window.theme.scrimHeavy
        opacity: 0 // The compositor handles background dimming.

        Behavior on opacity {
            NumberAnimation {
                duration: window.motion.fast
                easing.type: window.open ? window.motion.enterType : window.motion.exitType
                easing.bezierCurve: window.open ? window.motion.enterCurve : window.motion.exitCurve
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: window.hide()
        }
    }

    ShellSurface {
        id: card

        width: Math.min(window.width - 112, 1850)
        height: Math.min(window.height - 112, 1170)
        anchors.centerIn: parent

        theme: window.theme
        motion: window.motion
        surfaceLayer: ShellSurface.Pane
        cornerRadius: theme.radiusPanel

        // Opacity-only reveal: scaling a near-full-viewport cheatsheet
        // creates a noticeable zoom/glide from the centre.
        opacity: window.open ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: window.motion.normal
                easing.type: window.open ? window.motion.enterType : window.motion.exitType
                easing.bezierCurve: window.open ? window.motion.enterCurve : window.motion.exitCurve
            }
        }

        Item {
            id: sheetContent
            anchors.fill: parent
            anchors.margins: window.theme.spacing5
            opacity: window.theme.shellGlassEnabled ? 1 - scopedHelp.opacity * 0.56 : 1
            layer.enabled: scopedHelp.visible && window.theme.shellGlassEnabled
            layer.smooth: true
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: scopedHelp.opacity
                blurMax: 48
                maskEnabled: true
                maskSource: helpBlurMask
                autoPaddingEnabled: false
            }

            Item {
                id: header
                width: parent.width
                height: 66

                DetailHero {
                    width: parent.width - helpButton.width - window.theme.spacing3
                    height: parent.height
                    runtime: window.runtime
                    theme: window.theme
                    motion: window.motion
                    quiet: true
                    glyph: DesktopIcons.glyphFor("shortcuts")
                    glyphFont: "Symbols Nerd Font"
                    glyphColor: window.theme.roleColor("utility")
                    title: "Shortcuts"
                    detail: window.view === "keyboard" && window.query.trim().length ? window.searchResults.length + " physical assignment" + (window.searchResults.length === 1 ? "" : "s") : window.filteredBindingCount + " of " + window.runtime.keybindings.length + " bindings"
                }

                ShellSurface {
                    id: helpButton
                    width: 42
                    height: 42
                    scale: window.motion.enabled && helpPress.visualPressed ? window.motion.pressScaleNormal : 1
                    Behavior on scale {
                        enabled: window.motion.enabled
                        SpringAnimation {
                            spring: window.motion.pressSpring
                            damping: window.motion.pressDamping
                            epsilon: window.motion.pressEpsilon
                        }
                    }
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    theme: window.theme
                    motion: window.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: window.theme.radiusLarge
                    selected: window.helpOpen
                    fillColor: window.helpOpen ? window.theme.selectedTabFill : window.theme.expressiveSurface
                    Accessible.role: Accessible.Button
                    Accessible.name: "Keyboard help"

                    KeyHint {
                        anchors.centerIn: parent
                        runtime: window.runtime
                        theme: window.theme
                        shortcut: window.runtime.shellHint("HubTabs.help")
                        compact: true
                        emphasized: window.helpOpen
                    }
                }

                StateLayer {
                    id: helpPress
                    anchors.fill: helpButton
                    effectScaleX: helpButton.scale
                    effectScaleY: helpButton.scale
                    theme: window.theme
                    motion: window.motion
                    cornerRadius: window.theme.radiusLarge
                    selected: window.helpOpen
                    onActivated: {
                        window.helpOpen = !window.helpOpen;
                        keySink.forceActiveFocus();
                    }
                }
            }

            SearchFieldSurface {
                id: searchBox

                theme: window.theme
                motion: window.motion
                fieldFocused: search.activeFocus

                height: 52
                anchors {
                    top: header.bottom
                    right: parent.right
                    left: parent.left
                    topMargin: theme.spacing3
                }

                Text {
                    anchors {
                        left: parent.left
                        verticalCenter: parent.verticalCenter
                        leftMargin: window.theme.spacing3
                    }
                    visible: search.text.length === 0
                    text: "Search shortcuts…"
                    color: window.theme.textMuted
                    font.family: window.runtime.fontSans
                    font.pixelSize: window.theme.fontSize(13)
                }

                TextInput {
                    id: search

                    anchors {
                        fill: parent
                        leftMargin: window.theme.spacing3
                        rightMargin: window.theme.spacing3
                    }
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    color: window.theme.textStrong
                    selectionColor: window.theme.selectionFill
                    selectedTextColor: window.theme.textStrong
                    font.family: window.runtime.fontSans
                    font.pixelSize: window.theme.fontSize(13)
                    onTextChanged: {
                        window.query = text;
                        window.searchIndex = 0;
                        if (window.view === "keyboard") {
                            window.selectedKey = "";
                            window.selectedEncoder = "";
                        }
                        flick.contentY = 0;
                    }
                    Keys.priority: Keys.BeforeItem
                    Keys.onPressed: event => window.handleNavigation(event)
                }
            }

            Item {
                id: viewControls
                anchors {
                    top: searchBox.bottom
                    left: parent.left
                    right: parent.right
                    topMargin: window.theme.spacing2
                }
                height: toolbar.implicitHeight

                Flow {
                    id: toolbar
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, viewActions.implicitWidth + (boardActions.visible ? boardActions.preferredWidth + window.theme.spacing4 : 0))
                    spacing: window.theme.spacing4

                    Row {
                        id: viewActions
                        spacing: window.theme.spacing2

                        ShellAction {
                            id: listAction
                            width: implicitWidth
                            height: 40
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            icon: "󰉹"
                            title: "List"
                            actionId: "ShortcutCheatsheet.viewList"
                            active: window.view === "list"
                            activeColor: window.theme.choiceColor
                            onActivated: {
                                window.saveCamera();
                                preferences.set("view", "list");
                                keySink.forceActiveFocus();
                            }
                        }
                        ShellAction {
                            id: keyboardAction
                            width: implicitWidth
                            height: 40
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            icon: DesktopIcons.glyphFor("shortcuts")
                            title: "Keyboard"
                            actionId: "ShortcutCheatsheet.viewKeyboard"
                            active: window.view === "keyboard"
                            activeColor: window.theme.choiceColor
                            onActivated: {
                                preferences.set("view", "keyboard");
                                keySink.forceActiveFocus();
                            }
                        }
                    }

                    Flow {
                        id: boardActions
                        TextMetrics {
                            id: boardNameMetrics
                            text: boardAction.title
                            font.family: window.runtime.fontMono
                            font.pixelSize: window.theme.fontSupporting
                        }
                        readonly property real preferredWidth: boardAction.width + modifierAction.implicitWidth + (layerActions.visible ? layerActions.implicitWidth : 0) + zoomControls.implicitWidth + window.theme.spacing2 * (layerActions.visible ? 3 : 2)
                        width: Math.min(viewControls.width, preferredWidth)
                        height: implicitHeight
                        spacing: window.theme.spacing2
                        visible: window.view === "keyboard"

                        ShellAction {
                            id: boardAction
                            width: window.theme.showActionNames ? implicitWidth : Math.max(implicitWidth, boardNameMetrics.advanceWidth + horizontalPadding * 2 + inlineHintReserve + window.theme.spacing2)
                            height: 40
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            icon: DesktopIcons.glyphFor("input")
                            title: window.installedBoards.find(board => board.id === window.boardId)?.name || "No keyboard"
                            readback: window.theme.showActionNames ? "" : title
                            actionId: "ShortcutCheatsheet.board"
                            activeColor: window.theme.utilityColor
                            onActivated: {
                                window.nextBoard();
                                keySink.forceActiveFocus();
                            }
                        }

                        ShellAction {
                            id: modifierAction
                            width: implicitWidth
                            height: 40
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            icon: "󰈲"
                            title: ({
                                    all: "All mods",
                                    main: "Super",
                                    meh: "Meh",
                                    shift: "Shift"
                                })[window.modifierFilter]
                            readback: window.theme.showActionNames ? "" : (window.modifierFilter === "main" ? "Super" : window.modifierFilter === "all" ? "All" : window.modifierFilter)
                            actionId: "ShortcutCheatsheet.modifiers"
                            activeColor: window.theme.toggleColor
                            onActivated: {
                                window.cycleModifier();
                                keySink.forceActiveFocus();
                            }
                        }

                        Row {
                            id: layerActions
                            spacing: window.theme.spacing2
                            visible: window.keyboardProfile.layers.length > 1

                            ShellAction {
                                id: layerBack
                                width: implicitWidth
                                height: 40
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                compact: true
                                horizontalCompact: true
                                icon: "󰅁"
                                title: ""
                                Accessible.name: "Previous firmware layer"
                                actionId: "ShortcutCheatsheet.layerPrevious"
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.changeLayer(-1);
                                    keySink.forceActiveFocus();
                                }
                            }

                            ShellNumericInput {
                                id: layerNumber
                                width: Math.max(88, preferredWidth)
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                title: "Firmware layer"
                                value: window.layerIndex
                                minimum: 0
                                maximum: Math.max(0, window.keyboardProfile.layers.length - 1)
                                wholeNumber: true
                                inlineReadback: true
                                inlineFilled: true
                                inlineMinimumHeight: 40
                                readbackText: String(window.layerIndex)
                                editText: String(window.layerIndex)
                                editShortcut: window.runtime.shellHint("ShortcutCheatsheet.layerSet")
                                onValueCommitted: next => window.setLayer(next)
                                onEditEnded: keySink.forceActiveFocus()
                            }

                            ShellAction {
                                id: layerForward
                                width: implicitWidth
                                height: 40
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                compact: true
                                horizontalCompact: true
                                icon: "󰅂"
                                title: ""
                                Accessible.name: "Next firmware layer"
                                actionId: "ShortcutCheatsheet.layerNext"
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.changeLayer(1);
                                    keySink.forceActiveFocus();
                                }
                            }
                        }
                        Row {
                            id: zoomControls
                            spacing: window.theme.spacing1
                            ShellAction {
                                id: zoomFit
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                compact: true
                                horizontalCompact: true
                                height: 40
                                width: implicitWidth
                                icon: "󰁌"
                                title: window.zoomPercent === 100 ? "Restore" : "Fit"
                                actionId: "ShortcutCheatsheet.zoomFit"
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.zoomAtSelection(window.zoomPercent === 100 ? window.lastMagnification : 100);
                                    keySink.forceActiveFocus();
                                }
                            }
                            ShellAction {
                                id: zoomOut
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                compact: true
                                horizontalCompact: true
                                height: 40
                                width: implicitWidth
                                icon: "−"
                                title: ""
                                Accessible.name: "Zoom out"
                                actionId: "ShortcutCheatsheet.zoomOut"
                                enabled: window.zoomPercent > 100
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.zoomAtSelection(window.zoomPercent - 25);
                                    keySink.forceActiveFocus();
                                }
                            }
                            ShellNumericInput {
                                id: zoomNumber
                                width: Math.max(92, preferredWidth)
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                title: "Keyboard zoom"
                                value: window.zoomPercent
                                minimum: 100
                                maximum: window.maximumZoom
                                wholeNumber: false
                                unit: "%"
                                inlineReadback: true
                                inlineFilled: true
                                inlineMinimumHeight: 40
                                readbackText: window.zoomPercent + "%"
                                editText: String(window.zoomPercent)
                                editShortcut: window.runtime.shellHint("ShortcutCheatsheet.zoomEdit")
                                onValueCommitted: next => window.zoomAtSelection(next)
                                onEditEnded: keySink.forceActiveFocus()
                            }
                            ShellAction {
                                id: zoomIn
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                compact: true
                                horizontalCompact: true
                                height: 40
                                width: implicitWidth
                                icon: "+"
                                title: ""
                                Accessible.name: "Zoom in"
                                actionId: "ShortcutCheatsheet.zoomIn"
                                enabled: window.zoomPercent < window.maximumZoom
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.zoomAtSelection(window.zoomPercent + 25);
                                    keySink.forceActiveFocus();
                                }
                            }
                        }
                    }
                }
            }

            Item {
                id: keyboardPanel
                visible: window.view === "keyboard"
                anchors {
                    top: viewControls.bottom
                    left: parent.left
                    right: parent.right
                    bottom: footer.top
                    topMargin: window.theme.spacing3
                    bottomMargin: window.theme.spacing4
                }

                Text {
                    anchors.centerIn: parent
                    visible: window.keyboardProfile.keys.length === 0
                    text: window.boardLoading ? "Loading keyboard layout…" : "No keyboard geometry available. The List view is always available."
                    color: window.theme.textMuted
                    font.family: window.runtime.fontSans
                    font.pixelSize: window.theme.fontSize(14)
                }

                Flickable {
                    id: mapViewport
                    property KeyboardMap activeMap: null
                    anchors {
                        top: parent.top
                        left: parent.left
                        right: parent.right
                    }
                    height: parent.height * (window.query.trim().length ? (window.searchResults.length > 3 ? 0.53 : 0.67) : 0.73)
                    Behavior on height {
                        Anim {
                            motion: window.motion
                            type: Anim.FastSpatial
                        }
                    }
                    clip: true
                    contentWidth: mapLoader.width
                    contentHeight: mapLoader.height
                    boundsBehavior: Flickable.StopAtBounds
                    acceptedButtons: Qt.LeftButton
                    onMovementEnded: {
                        window.selectNearestVisibleKey();
                        cameraSaveDelay.restart();
                    }
                    onContentXChanged: if (!window.restoringCamera && window.open && window.zoomPercent > 100)
                        cameraSaveDelay.restart()
                    onContentYChanged: if (!window.restoringCamera && window.open && window.zoomPercent > 100)
                        cameraSaveDelay.restart()

                    HoverHandler {
                        id: mapPointer
                        onHoveredChanged: {
                            if (!hovered)
                                window.hoverBlocked = false;
                        }
                        onPointChanged: {
                            if (window.hoverBlocked && (point.scenePosition.x !== window.blockedHoverPosition.x || point.scenePosition.y !== window.blockedHoverPosition.y))
                                window.hoverBlocked = false;
                        }
                    }

                    DragHandler {
                        id: middlePan
                        target: null
                        acceptedButtons: Qt.MiddleButton
                        property real originX: 0
                        property real originY: 0
                        onActiveChanged: {
                            if (active) {
                                originX = mapViewport.contentX;
                                originY = mapViewport.contentY;
                            } else {
                                window.selectNearestVisibleKey();
                                cameraSaveDelay.restart();
                            }
                        }
                        onTranslationChanged: {
                            mapViewport.contentX = Math.max(0, Math.min(mapViewport.contentWidth - mapViewport.width, originX - translation.x));
                            mapViewport.contentY = Math.max(0, Math.min(mapViewport.contentHeight - mapViewport.height, originY - translation.y));
                        }
                    }

                    function revealSelection(): void {
                        const map = activeMap;
                        const key = window.keyboardProfile.keys.find(item => item.id === window.selectedKey);
                        if (!map || !key)
                            return;
                        const left = map.offsetX + (key.x - map.bounds.x) * map.keyScale;
                        const top = map.offsetY + (key.y - map.bounds.y) * map.keyScale;
                        const padding = 12;
                        contentX = Math.max(0, Math.min(contentWidth - width, left < contentX + padding ? left - padding : left + key.w * map.keyScale > contentX + width - padding ? left + key.w * map.keyScale - width + padding : contentX));
                        contentY = Math.max(0, Math.min(contentHeight - height, top < contentY + padding ? top - padding : top + key.h * map.keyScale > contentY + height - padding ? top + key.h * map.keyScale - height + padding : contentY));
                    }

                    Loader {
                        id: mapLoader
                        width: Math.max(mapViewport.width, mapViewport.activeMap ? mapViewport.activeMap.bounds.w * mapViewport.activeMap.fitScale * window.zoomPercent / 100 + 12 : mapViewport.width)
                        height: Math.max(mapViewport.height, mapViewport.activeMap ? mapViewport.activeMap.bounds.h * mapViewport.activeMap.fitScale * window.zoomPercent / 100 + 12 : mapViewport.height)
                        active: window.open && window.view === "keyboard" && window.keyboardProfile.keys.length > 0
                        sourceComponent: Component {
                            KeyboardMap {
                                Component.onCompleted: mapViewport.activeMap = this
                                Component.onDestruction: {
                                    if (mapViewport.activeMap === this)
                                        mapViewport.activeMap = null;
                                }
                                runtime: window.runtime
                                theme: window.theme
                                motion: window.motion
                                profile: window.keyboardProfile
                                zoomFactor: window.zoomPercent / 100
                                viewportWidth: mapViewport.width
                                viewportHeight: mapViewport.height
                                layerIndex: window.layerIndex
                                matches: window.keyboardMatches
                                selectedKey: window.selectedKey
                                hoveredKey: window.hoveredKey || window.previewHoveredKey
                                onKeySelected: id => {
                                    window.selectedKey = id;
                                    keySink.forceActiveFocus();
                                }
                                onKeyHovered: (id, hovered, sceneX, sceneY) => {
                                    if (!hovered) {
                                        if (window.hoveredKey === id)
                                            window.hoveredKey = "";
                                        return;
                                    }
                                    if (window.hoverBlocked && sceneX === window.blockedHoverPosition.x && sceneY === window.blockedHoverPosition.y)
                                        return;
                                    window.hoverBlocked = false;
                                    window.lastHoverPosition = Qt.point(sceneX, sceneY);
                                    window.hoveredKey = id;
                                }
                            }
                        }
                    }
                }

                MouseArea {
                    anchors.fill: mapViewport
                    acceptedButtons: Qt.NoButton
                    onWheel: event => {
                        if (event.modifiers & Qt.ControlModifier) {
                            const delta = event.angleDelta.y || event.pixelDelta.y;
                            if (delta)
                                window.setZoom(window.zoomPercent + (delta > 0 ? 25 : -25), event.x, event.y);
                            event.accepted = true;
                        } else {
                            event.accepted = false;
                        }
                    }
                }

                Column {
                    anchors {
                        top: mapViewport.bottom
                        left: parent.left
                        right: parent.right
                        topMargin: window.theme.spacing3
                    }
                    spacing: window.theme.spacing2
                    visible: window.keyboardProfile.keys.length > 0

                    Text {
                        width: parent.width
                        visible: (window.keyboardProfile.encoders || []).length > 0
                        text: (window.keyboardProfile.encoders || []).map((encoder, index) => {
                            const actions = encoder.layers?.[window.layerIndex];
                            if (!actions)
                                return "";
                            return "Encoder" + (window.keyboardProfile.encoders.length > 1 ? " " + (index + 1) : "") + ":  ↶ " + ShortcutMap.legend(actions.ccw) + "  ·  ↷ " + ShortcutMap.legend(actions.cw);
                        }).filter(Boolean).join("   ·   ")
                        wrapMode: Text.Wrap
                        font.family: window.runtime.fontSans
                        font.pixelSize: window.theme.fontSize(13)
                        color: window.theme.textMuted
                    }

                    Text {
                        width: parent.width
                        visible: (window.keyboardProfile.combos || []).length > 0
                        text: (window.keyboardProfile.combos || []).length + " firmware combo(s) defined · multi-key actions are not represented as individual shortcuts"
                        wrapMode: Text.Wrap
                        font.family: window.runtime.fontSans
                        font.pixelSize: window.theme.fontSize(13)
                        color: window.theme.textMuted
                    }

                    Text {
                        id: statusLabel
                        width: parent.width
                        wrapMode: Text.WordWrap
                        text: {
                            if (!window.keyboardProfile.layers.length)
                                return "Physical layout only · Firmware mapping unavailable";
                            const selected = window.keyboardProfile.keys.find(key => key.id === window.inspectedKey);
                            if (!selected)
                                return window.selectedEncoder || "Hover or select a key · matching shortcuts below";
                            const assignment = window.inspectedAssignment;
                            const label = window.keyboardProfile.layers[assignment.layer]?.labels?.[selected.id] || selected.label || "";
                            const macro = !!assignment.tap?.macro;
                            const tap = macro ? "Macro" : ShortcutMap.tapDescription(assignment.tap) || ShortcutMap.legend(assignment.code);
                            const hold = ShortcutMap.holdDescription(assignment.hold);
                            const name = label && label !== tap ? label + "  ·  " : "";
                            if (tap && hold)
                                return name + "Tap: " + tap + "  ·  Hold: " + hold;
                            return name + (tap || hold || selected.id);
                        }
                        font.family: window.runtime.fontSans
                        font.pixelSize: window.theme.fontSize(14)
                        color: window.theme.textMuted
                    }

                    Text {
                        visible: !window.query.trim().length && window.inspectedKey.length > 0 && !(window.keyboardMatches[window.inspectedKey] || []).length
                        text: "No desktop shortcuts for this key with the selected filter"
                        color: window.theme.textMuted
                        font.family: window.runtime.fontSans
                        font.pixelSize: window.theme.fontSize(13)
                    }

                    Text {
                        width: parent.width
                        visible: window.query.trim().length > 0 && window.searchResults.length === 0
                        text: "No matching keys on any layer of this keyboard"
                        color: window.theme.textMuted
                        font.family: window.runtime.fontSans
                        font.pixelSize: window.theme.fontSize(14)
                    }

                    ListView {
                        id: searchList
                        signal activateSelected
                        width: parent.width
                        height: Math.min(Math.max(window.theme.minActionTarget, contentHeight), keyboardPanel.height * 0.26)
                        visible: window.query.trim().length > 0
                        clip: true
                        spacing: window.theme.spacing1
                        boundsBehavior: Flickable.StopAtBounds
                        model: visible ? window.searchResults : []
                        currentIndex: window.searchIndex
                        delegate: ShellAction {
                            id: searchResultAction
                            required property int index
                            required property var modelData
                            opacity: 0
                            Component.onCompleted: opacity = 1
                            Behavior on opacity {
                                Anim {
                                    motion: window.motion
                                    type: Anim.FastEffects
                                }
                            }
                            width: searchList.width
                            height: Math.max(window.theme.minActionTarget, implicitHeight)
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            title: modelData.key + " · " + modelData.description
                            readback: window.resultLayerName(modelData)
                            active: window.searchIndex === index
                            activeColor: window.theme.choiceColor
                            onActivated: window.jumpToResult(index)
                            Connections {
                                target: searchList
                                function onActivateSelected() {
                                    if (searchResultAction.index === searchList.currentIndex)
                                        searchResultAction.trigger();
                                }
                            }
                        }
                    }

                    Flickable {
                        id: detailsViewport
                        visible: !window.query.trim().length
                        width: parent.width
                        height: Math.max(36, keyboardPanel.height * 0.22)
                        clip: true
                        contentWidth: width
                        contentHeight: details.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds

                        Column {
                            id: details
                            width: parent.width
                            spacing: window.theme.spacing1
                            Repeater {
                                model: window.detailsKey ? (window.keyboardMatches[window.detailsKey] || []) : window.previewBindings()
                                delegate: Item {
                                    id: detailRow
                                    required property var modelData
                                    width: details.width
                                    height: modelData.physicalId ? previewAction.height : detailText.implicitHeight

                                    ShellAction {
                                        id: previewAction
                                        visible: !!detailRow.modelData.physicalId
                                        width: parent.width
                                        height: Math.max(window.theme.minActionTarget, implicitHeight)
                                        runtime: window.runtime
                                        theme: window.theme
                                        motion: window.motion
                                        compact: true
                                        horizontalCompact: true
                                        quietAction: true
                                        title: detailRow.modelData.description
                                        readback: detailRow.modelData.key
                                        activeColor: window.theme.choiceColor
                                        onActivated: {
                                            window.selectedKey = detailRow.modelData.physicalId;
                                            mapViewport.revealSelection();
                                            keySink.forceActiveFocus();
                                        }
                                        HoverHandler {
                                            onHoveredChanged: {
                                                if (hovered)
                                                    window.previewHoveredKey = detailRow.modelData.physicalId;
                                                else if (window.previewHoveredKey === detailRow.modelData.physicalId)
                                                    window.previewHoveredKey = "";
                                            }
                                        }
                                    }

                                    Text {
                                        id: detailText
                                        visible: !previewAction.visible
                                        width: parent.width
                                        text: detailRow.modelData.key + "   " + detailRow.modelData.description
                                        color: window.theme.textStrong
                                        font.family: window.runtime.fontSans
                                        font.pixelSize: window.theme.fontSize(16)
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Flickable {
                id: flick
                visible: window.view === "list"
                anchors {
                    top: viewControls.bottom
                    right: parent.right
                    bottom: footer.top
                    left: parent.left
                    topMargin: window.theme.spacing4
                    bottomMargin: window.theme.spacing4
                }

                clip: true
                contentWidth: width
                contentHeight: sectionGrid.implicitHeight
                boundsBehavior: Flickable.StopAtBounds

                Grid {
                    id: sectionGrid

                    width: parent.width
                    // Three columns on wide displays, without truncating labels.
                    columns: width >= 1200 ? 3 : (width >= 780 ? 2 : 1)
                    columnSpacing: window.theme.spacing5
                    rowSpacing: window.theme.spacing5

                    Repeater {
                        model: window.view === "list" ? window.sections : []

                        delegate: Column {
                            id: shortcutSection
                            required property var modelData

                            width: (sectionGrid.width - sectionGrid.columnSpacing * (sectionGrid.columns - 1)) / sectionGrid.columns
                            spacing: window.theme.spacing2

                            Text {
                                text: shortcutSection.modelData.title
                                color: window.theme.readableRoleColor(window.sectionRole(shortcutSection.modelData.title))
                                font.family: window.runtime.fontSans
                                font.pixelSize: window.theme.fontSize(15)
                                font.weight: Font.DemiBold
                                font.letterSpacing: 1.6
                            }

                            Repeater {
                                model: shortcutSection.modelData.items

                                delegate: Row {
                                    id: shortcutBinding
                                    required property var modelData

                                    width: shortcutSection.width
                                    height: Math.max(bindingKey.height, bindingDescription.implicitHeight)
                                    spacing: window.theme.spacing2

                                    ShellSurface {
                                        id: bindingKey
                                        width: 135
                                        height: 43
                                        anchors.verticalCenter: parent.verticalCenter
                                        theme: window.theme
                                        motion: window.motion
                                        surfaceLayer: ShellSurface.Control
                                        cornerRadius: theme.radiusSmall

                                        KeyChord {
                                            anchors.centerIn: parent
                                            shortcut: shortcutBinding.modelData.key
                                            fontFamily: window.runtime.fontMono
                                            textColor: window.theme.textStrong
                                            fontSize: window.theme.fontSize(18)
                                        }
                                    }

                                    Text {
                                        id: bindingDescription
                                        width: shortcutBinding.width - bindingKey.width - shortcutBinding.spacing
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: shortcutBinding.modelData.description
                                        color: window.theme.textStrong
                                        font.family: window.runtime.fontSans
                                        font.pixelSize: window.theme.fontSize(17)
                                        wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Text {
                anchors.centerIn: flick
                visible: window.view === "list" && window.query.trim().length > 0 && window.filteredBindingCount === 0
                text: "No matching shortcuts"
                color: window.theme.textMuted
                font.family: window.runtime.fontSans
                font.pixelSize: window.theme.fontSize(14)
            }

            Rectangle {
                id: scrollTrack
                anchors {
                    top: flick.top
                    right: flick.right
                    bottom: flick.bottom
                }
                width: 3
                radius: 2
                color: window.theme.outline
                opacity: 0.28
                visible: window.view === "list" && flick.contentHeight > flick.height + 1

                Rectangle {
                    width: parent.width
                    height: Math.max(36, parent.height * Math.min(1, flick.height / flick.contentHeight))
                    y: {
                        const maxScroll = Math.max(0, flick.contentHeight - flick.height);
                        if (maxScroll === 0)
                            return 0;

                        return (parent.height - height) * Math.max(0, Math.min(1, flick.contentY / maxScroll));
                    }
                    radius: parent.radius
                    color: window.theme.progressColor
                    opacity: 0.82
                }
            }

            Item {
                id: footer
                anchors {
                    right: parent.right
                    bottom: parent.bottom
                    left: parent.left
                }
                height: navigationHint.implicitHeight

                KeyHintStrip {
                    id: navigationHint
                    width: parent.width
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    runtime: window.runtime
                    theme: window.theme
                    hints: {
                        const hints = [];
                        if (window.view === "keyboard") {
                            if (search.activeFocus) {
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.scrollSearch"),
                                    label: "Results"
                                });
                                if (window.searchResults.length)
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.locate"),
                                        label: "Locate"
                                    });
                                if (window.resultOverflow)
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.page"),
                                        label: "Page"
                                    });
                            } else {
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.legend.keys"),
                                    label: "Navigate keys"
                                });
                                if (window.zoomPercent > 100)
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.legend.pan"),
                                        label: "Pan"
                                    });
                                if (window.detailsOverflow) {
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.legend.half_page_up_down"),
                                        label: "Scroll"
                                    });
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.page"),
                                        label: "Page"
                                    });
                                }
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.search"),
                                    label: "Search"
                                });
                            }
                        } else {
                            if (window.listOverflow) {
                                hints.push({
                                    shortcut: window.runtime.shellHint(search.activeFocus ? "ShortcutCheatsheet.scrollSearch" : "ShortcutCheatsheet.scroll"),
                                    label: "Scroll"
                                });
                                if (!search.activeFocus)
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.legend.half_page_up_down"),
                                        label: "Half page"
                                    });
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.page"),
                                    label: "Page"
                                });
                            }
                            if (!search.activeFocus)
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.search"),
                                    label: "Search"
                                });
                        }
                        hints.push({
                            shortcut: window.runtime.shellHint("ShortcutCheatsheet.navigate"),
                            label: search.activeFocus ? "Navigate" : "Focus search"
                        });
                        hints.push({
                            shortcut: window.runtime.shellHint(search.activeFocus ? "ShortcutCheatsheet.back" : "ShortcutCheatsheet.close"),
                            label: search.activeFocus ? "Back" : "Close"
                        });
                        return hints;
                    }
                }
            }

            FocusScope {
                id: keySink
                anchors.fill: parent
                focus: window.open

                Keys.onPressed: event => window.handleNavigation(event)
            }
        }

        EdgeFeatherMask {
            id: helpBlurMask
            anchors.fill: sheetContent
            active: scopedHelp.visible && window.theme.shellGlassEnabled
        }

        WidgetHelp {
            id: scopedHelp
            ownsKeyboard: false
            anchors.fill: parent
            runtime: window.runtime
            theme: window.theme
            motion: window.motion
            open: window.helpOpen
            backdropRadius: window.theme.radiusPanel
            contentArea: sheetContent
            title: "Shortcut sheet controls"
            bindings: [
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.keys"),
                    action: "Select physical key",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.board"),
                    action: "Next keyboard",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.modifiers"),
                    action: "Filter modifiers",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.layerPrevious") + " / " + window.runtime.shellHint("ShortcutCheatsheet.layerNext"),
                    action: "Previous / next firmware layer",
                    visible: window.view === "keyboard" && !search.activeFocus && window.keyboardProfile.layers.length > 1
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.layerSet"),
                    action: "Enter an exact firmware layer number",
                    visible: window.view === "keyboard" && !search.activeFocus && window.keyboardProfile.layers.length > 1
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.zoomEdit"),
                    action: "Enter exact magnification",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.zoomFit"),
                    action: "Fit the whole keyboard",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.pan"),
                    action: "Pan the keyboard",
                    visible: window.view === "keyboard" && !search.activeFocus && window.zoomPercent > 100
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.viewList") + " / " + window.runtime.shellHint("ShortcutCheatsheet.viewKeyboard"),
                    action: "List / Keyboard views",
                    visible: !search.activeFocus
                },
                {
                    key: search.activeFocus ? window.runtime.shellHint("ShortcutCheatsheet.scrollSearch") : window.runtime.shellHint("ShortcutCheatsheet.scroll"),
                    action: "Scroll down / up",
                    visible: window.listOverflow
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.half_page_up_down"),
                    action: "Half page up / down",
                    visible: window.listOverflow && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.page"),
                    action: "Scroll by page",
                    visible: window.listOverflow
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.page"),
                    action: "Page through overflowing keyboard details",
                    visible: window.view === "keyboard" && !search.activeFocus && window.detailsOverflow
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.search"),
                    action: "Focus search",
                    visible: !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.navigate"),
                    action: "Switch search / navigation"
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.back"),
                    action: "Leave search, then close"
                },
                {
                    key: window.runtime.shellHint("HubTabs.help"),
                    action: "Toggle these controls"
                }
            ].filter(entry => entry.visible !== false)
            onDismissed: window.helpOpen = false
        }
    }
}
