pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "DesktopIcons.js" as DesktopIcons
import "KeyboardShortcutMap.js" as ShortcutMap

Item {
    id: window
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
    readonly property string boardId: preferences.value("keyboard")
    readonly property var installedBoards: parseBoardIndex(boardIndex.text())
    readonly property var keyboardProfile: parseProfile(boardFile.text())
    readonly property var keyboardMatches: open && view === "keyboard" ? ShortcutMap.matches(keyboardProfile, filteredBindings, modifierFilter, layerIndex) : ({})
    readonly property var searchResults: open && view === "keyboard" && query.trim().length > 0 ? ShortcutMap.search(preparedIndex, query, modifierFilter) : []
    property int searchIndex: 0
    property string selectedEncoder: ""
    readonly property bool listOverflow: view === "list" && flick.contentHeight > flick.height + 1
    readonly property bool mapOverflow: view === "keyboard" && (mapViewport.contentWidth > mapViewport.width + 1 || mapViewport.contentHeight > mapViewport.height + 1)
    readonly property bool mapPageOverflow: view === "keyboard" && mapViewport.contentHeight > mapViewport.height + 1
    readonly property bool resultOverflow: view === "keyboard" && search.activeFocus && searchList.contentHeight > searchList.height + 1
    readonly property bool detailsOverflow: view === "keyboard" && !query.trim().length && detailsViewport.contentHeight > detailsViewport.height + 1
    onSearchResultsChanged: searchIndex = Math.max(0, Math.min(searchIndex, searchResults.length - 1))
    readonly property var selectedAssignment: ShortcutMap.effectiveKey(keyboardProfile, layerIndex, selectedKey)
    onKeyboardProfileChanged: {
        searchIndex = 0;
        mapViewport.zoomed = false;
        selectedEncoder = "";
        layerIndex = Math.min(layerIndex, Math.max(0, keyboardProfile.layers.length - 1));
        if (!keyboardProfile.keys.some(key => key.id === selectedKey))
            selectedKey = "";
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
                keyboard: "us-ansi"
            })
        validators: ({
                view: value => value === "list" || value === "keyboard",
                keyboard: value => typeof value === "string" && /^[a-z0-9][a-z0-9-]*$/.test(value)
            })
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
        path: window.configHome + "/desktop-shell/keyboards/" + window.boardId + ".json"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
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

    function jumpToResult(index: int): void {
        const result = searchResults[index];
        if (!result)
            return;
        searchIndex = index;
        layerIndex = result.layer;
        selectedKey = result.physicalId;
        selectedEncoder = result.kind === "encoder" ? result.description + ": " + result.key : "";
        if (result.physicalId) {
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(result.physicalId);
        }
        keySink.forceActiveFocus();
    }

    function changeLayer(delta: int): void {
        const count = keyboardProfile.layers.length;
        if (!count)
            return;
        layerIndex = (layerIndex + delta + count) % count;
        selectedKey = "";
        selectedEncoder = "";
    }

    function toggleZoom(): void {
        mapViewport.zoomed = !mapViewport.zoomed;
        if (!mapViewport.zoomed) {
            mapViewport.contentX = 0;
            mapViewport.contentY = 0;
        } else {
            Qt.callLater(mapViewport.revealSelection);
        }
    }

    function nextBoard(): void {
        if (!installedBoards.length)
            return;
        const current = installedBoards.findIndex(board => board.id === boardId);
        preferences.set("keyboard", installedBoards[(current + 1) % installedBoards.length].id);
        layerIndex = 0;
        selectedKey = "";
        selectedEncoder = "";
        mapViewport.zoomed = false;
        mapViewport.contentX = 0;
        mapViewport.contentY = 0;
    }

    function moveSelection(direction: string): void {
        const keys = keyboardProfile.keys;
        if (!keys.length)
            return;
        const selected = keys.find(key => key.id === selectedKey);
        if (!selected) {
            selectedKey = keys[0].id;
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(selectedKey);
            return;
        }
        const sx = selected.x + selected.w / 2;
        const sy = selected.y + selected.h / 2;
        let next = null;
        let best = Infinity;
        for (const key of keys) {
            const dx = key.x + key.w / 2 - sx;
            const dy = key.y + key.h / 2 - sy;
            const along = (direction === "right" ? dx : direction === "left" ? -dx : direction === "down" ? dy : -dy);
            if (along <= 0.05)
                continue;
            const across = direction === "right" || direction === "left" ? dy : dx;
            const distance = along * along + across * across * 2;
            if (distance < best) {
                best = distance;
                next = key;
            }
        }
        if (next) {
            selectedKey = next.id;
            mapViewport.revealSelection();
            mapViewport.activeMap?.triggerKey(next.id);
        }
    }

    visible: open || closing

    anchors.fill: parent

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
        if (event.isAutoRepeat && event.key === window.runtime.shellKeyCode("help", "Escape")) {
            event.accepted = true;
            return;
        }
        if (event.key === window.runtime.shellKeyCode("help", "Escape")) {
            if (helpOpen)
                helpOpen = false;
            else if (search.activeFocus)
                keySink.forceActiveFocus();
            else
                window.hide();
            event.accepted = true;
        } else if (helpOpen) {
            if (event.key === window.runtime.shellKeyCode("help", "Question")) {
                if (!event.isAutoRepeat)
                    helpPress.trigger();
                event.accepted = true;
            }
        } else if (view === "keyboard" && search.activeFocus && query.trim() && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
            if (searchResults.length) {
                searchIndex = Math.max(0, Math.min(searchResults.length - 1, searchIndex + (event.key === Qt.Key_Down ? 1 : -1)));
                searchList.positionViewAtIndex(searchIndex, ListView.Contain);
            }
            event.accepted = true;
        } else if (view === "keyboard" && search.activeFocus && query.trim() && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            if (!event.isAutoRepeat) {
                if (searchList.currentItem)
                    searchList.activateSelected();
                else
                    jumpToResult(searchIndex);
            }
            event.accepted = true;
        } else if (view === "keyboard" && search.activeFocus && resultOverflow && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown)) {
            searchIndex = Math.max(0, Math.min(searchResults.length - 1, searchIndex + (event.key === Qt.Key_PageDown ? 1 : -1) * Math.max(1, Math.floor(searchList.height / window.theme.minActionTarget))));
            searchList.positionViewAtIndex(searchIndex, ListView.Contain);
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && (mapPageOverflow || detailsOverflow) && (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown || event.key === window.runtime.shellKeyCode("help", "U") || event.key === window.runtime.shellKeyCode("help", "D"))) {
            const owner = mapPageOverflow ? mapViewport : detailsViewport;
            const delta = (event.key === Qt.Key_PageDown || event.key === window.runtime.shellKeyCode("help", "D") ? 1 : -1) * owner.height * 0.8;
            owner.contentY = Math.max(0, Math.min(owner.contentHeight - owner.height, owner.contentY + delta));
            event.accepted = true;
        } else if (event.key === window.runtime.shellKeyCode("help", "Tab")) {
            if (search.activeFocus)
                keySink.forceActiveFocus();
            else
                search.forceActiveFocus();
            event.accepted = true;
        } else if (!search.activeFocus && event.key === window.runtime.shellKeyCode("help", "Slash")) {
            search.forceActiveFocus();
            event.accepted = true;
        } else if (!search.activeFocus && event.key === window.runtime.shellKeyCode("help", "Question")) {
            if (!event.isAutoRepeat)
                helpPress.trigger();
            event.accepted = true;
        } else if (!search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.viewList", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                listAction.trigger();
            event.accepted = true;
        } else if (!search.activeFocus && window.runtime.shellMatchesHint("ShortcutCheatsheet.viewKeyboard", event.key, event.modifiers)) {
            if (!event.isAutoRepeat)
                keyboardAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && event.key === window.runtime.shellKeyCode("help", "Z")) {
            if (!event.isAutoRepeat)
                zoomAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && event.key === window.runtime.shellKeyCode("help", "B")) {
            if (!event.isAutoRepeat)
                boardAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && event.key === window.runtime.shellKeyCode("help", "M")) {
            if (!event.isAutoRepeat)
                modifierAction.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && event.key === window.runtime.shellKeyCode("help", "BracketLeft")) {
            if (!event.isAutoRepeat)
                layerBack.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && event.key === window.runtime.shellKeyCode("help", "BracketRight")) {
            if (!event.isAutoRepeat)
                layerForward.trigger();
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "left", event.key)) {
            moveSelection("left");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "right", event.key)) {
            moveSelection("right");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "up", event.key)) {
            moveSelection("up");
            event.accepted = true;
        } else if (view === "keyboard" && !search.activeFocus && window.runtime.shellNavigates("help", "down", event.key)) {
            moveSelection("down");
            event.accepted = true;
        } else if (view === "list" && window.runtime.shellNavigates("help", "up", event.key, search.activeFocus ? "arrows" : "all")) {
            flick.contentY = Math.max(0, flick.contentY - 72);
            event.accepted = true;
        } else if (view === "list" && window.runtime.shellNavigates("help", "down", event.key, search.activeFocus ? "arrows" : "all")) {
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + 72);
            event.accepted = true;
        } else if (view === "list" && (event.key === window.runtime.shellKeyCode("help", "PageUp") || (!search.activeFocus && event.key === window.runtime.shellKeyCode("help", "U")))) {
            flick.contentY = Math.max(0, flick.contentY - flick.height * (event.key === window.runtime.shellKeyCode("help", "U") ? 0.5 : 0.8));
            event.accepted = true;
        } else if (view === "list" && (event.key === window.runtime.shellKeyCode("help", "PageDown") || (!search.activeFocus && event.key === window.runtime.shellKeyCode("help", "D")))) {
            flick.contentY = Math.min(Math.max(0, flick.contentHeight - flick.height), flick.contentY + flick.height * (event.key === window.runtime.shellKeyCode("help", "D") ? 0.5 : 0.8));
            event.accepted = true;
        }
    }

    function show(): void {
        closeTimer.stop();
        open = true;
        closing = false;
        search.text = "";
        flick.contentY = 0;
        mapViewport.zoomed = false;
        keySink.forceActiveFocus();
    }

    function hide(): void {
        if (!open)
            return;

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
            anchors.fill: parent
            anchors.margins: window.theme.spacing5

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
                        readonly property real preferredWidth: boardAction.width + modifierAction.implicitWidth + zoomAction.implicitWidth + (layerActions.visible ? layerActions.implicitWidth : 0) + window.theme.spacing2 * (layerActions.visible ? 3 : 2)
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

                        ShellAction {
                            id: zoomAction
                            width: implicitWidth
                            height: 40
                            runtime: window.runtime
                            theme: window.theme
                            motion: window.motion
                            compact: true
                            horizontalCompact: true
                            icon: mapViewport.zoomed ? "󰍉" : "󰍌"
                            title: mapViewport.zoomed ? "Fit keyboard" : "Zoom keyboard"
                            actionId: "ShortcutCheatsheet.zoom"
                            active: mapViewport.zoomed
                            activeColor: window.theme.searchColor
                            onActivated: {
                                window.toggleZoom();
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
                                visible: window.keyboardProfile.layers.length > 1
                                icon: "󰅁"
                                title: "Previous layer"
                                actionId: "ShortcutCheatsheet.layerPrevious"
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.changeLayer(-1);
                                    keySink.forceActiveFocus();
                                }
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
                                visible: window.keyboardProfile.layers.length > 1
                                icon: "󰅂"
                                title: window.keyboardProfile.layers[window.layerIndex]?.name || "Layer"
                                readback: window.theme.showActionNames ? "" : String(window.layerIndex)
                                actionId: "ShortcutCheatsheet.layerNext"
                                activeColor: window.theme.roleColor("resources")
                                onActivated: {
                                    window.changeLayer(1);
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
                    text: "No keyboard geometry available. The List view is always available."
                    color: window.theme.textMuted
                    font.family: window.runtime.fontSans
                    font.pixelSize: window.theme.fontSize(14)
                }

                Flickable {
                    id: mapViewport
                    property bool zoomed: false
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
                        width: mapViewport.zoomed ? Math.max(mapViewport.width, mapViewport.activeMap?.implicitWidth || 0) : mapViewport.width
                        height: mapViewport.zoomed ? Math.max(mapViewport.height, mapViewport.activeMap?.implicitHeight || 0) : mapViewport.height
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
                                layerIndex: window.layerIndex
                                matches: window.keyboardMatches
                                selectedKey: window.selectedKey
                                onKeySelected: id => {
                                    window.selectedKey = id;
                                    keySink.forceActiveFocus();
                                }
                                onKeyHovered: id => {
                                    if (!window.query.trim().length)
                                        window.selectedKey = id;
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    anchors {
                        right: mapViewport.right
                        bottom: mapViewport.bottom
                        margins: window.theme.spacing2
                    }
                    visible: window.mapOverflow
                    width: panHint.implicitWidth + window.theme.spacing3 * 2
                    height: panHint.implicitHeight + window.theme.spacing2
                    radius: window.theme.radiusMedium
                    color: window.theme.expressiveSurface
                    border.color: window.theme.subtleBorder
                    Text {
                        id: panHint
                        anchors.centerIn: parent
                        text: "Drag to pan · Z to fit"
                        color: window.theme.textMuted
                        font.family: window.runtime.fontMono
                        font.pixelSize: window.theme.fontSize(12)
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
                        text: {
                            if (!window.keyboardProfile.layers.length)
                                return "Physical layout only · Firmware mapping unavailable";
                            const selected = window.keyboardProfile.keys.find(key => key.id === window.selectedKey);
                            if (!selected)
                                return window.selectedEncoder || "Hover or select a key · matching shortcuts below";
                            const assignment = window.selectedAssignment;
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
                        visible: !window.query.trim().length && window.selectedKey.length > 0 && !(window.keyboardMatches[window.selectedKey] || []).length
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
                                model: window.selectedKey ? (window.keyboardMatches[window.selectedKey] || []) : window.previewBindings()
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
                                                    window.selectedKey = detailRow.modelData.physicalId;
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
                                        shortcut: "Enter",
                                        label: "Locate"
                                    });
                                if (window.resultOverflow)
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShortcutCheatsheet.page"),
                                        label: "Page"
                                    });
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.back"),
                                    label: "Back"
                                });
                            } else {
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.legend.keys"),
                                    label: "Navigate keys"
                                });
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.zoom"),
                                    label: mapViewport.zoomed ? "Fit" : "Zoom"
                                });
                                if (window.mapPageOverflow || window.detailsOverflow) {
                                    hints.push({
                                        shortcut: window.runtime.shellHint("ShellExpansionHost.scroll"),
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
                                hints.push({
                                    shortcut: window.runtime.shellHint("ShortcutCheatsheet.close"),
                                    label: "Close"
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
                                        shortcut: window.runtime.shellHint("ShellExpansionHost.scroll"),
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
                            hints.push({
                                shortcut: window.runtime.shellHint(search.activeFocus ? "ShortcutCheatsheet.back" : "ShortcutCheatsheet.close"),
                                label: search.activeFocus ? "Back" : "Close"
                            });
                        }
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

        WidgetHelp {
            anchors.fill: parent
            runtime: window.runtime
            theme: window.theme
            motion: window.motion
            open: window.helpOpen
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
                    key: window.runtime.shellHint("ShortcutCheatsheet.viewList") + " / " + window.runtime.shellHint("ShortcutCheatsheet.viewKeyboard"),
                    action: "List / Keyboard views",
                    visible: !search.activeFocus
                },
                {
                    key: search.activeFocus ? window.runtime.shellHint("ShortcutCheatsheet.scrollSearch") : window.runtime.shellHint("ShortcutCheatsheet.legend.scroll_down_up"),
                    action: "Scroll down / up",
                    visible: window.listOverflow
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.half_page_up_down"),
                    action: "Half page up / down",
                    visible: window.listOverflow && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.scroll_by_page"),
                    action: "Scroll by page",
                    visible: window.listOverflow
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.zoom"),
                    action: mapViewport.zoomed ? "Fit whole keyboard" : "Zoom into physical keyboard",
                    visible: window.view === "keyboard" && !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.page"),
                    action: "Page through overflowing keyboard details",
                    visible: window.view === "keyboard" && !search.activeFocus && (window.mapPageOverflow || window.detailsOverflow)
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.focus_search"),
                    action: "Focus search",
                    visible: !search.activeFocus
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.switch_search_navigation"),
                    action: window.view === "keyboard" && search.activeFocus ? "Search results: ↑/↓, Enter to locate" : "Switch search / navigation"
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.leave_search_then_close"),
                    action: "Leave search, then close"
                },
                {
                    key: window.runtime.shellHint("ShortcutCheatsheet.legend.toggle_these_controls"),
                    action: "Toggle these controls"
                }
            ].filter(entry => entry.visible !== false)
            onDismissed: window.helpOpen = false
        }
    }
}
