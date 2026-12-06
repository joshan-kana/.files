pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import Quickshell
import "qml" as Desktop

ShellRoot {
    id: testRoot

    Desktop.RuntimeConfig {
        id: runtime
    }
    Desktop.Theme {
        id: theme
        runtime: runtime
        textScale: viewport.scaleForTest
        showActionNames: viewport.namesForTest
    }
    Desktop.Motion {
        id: motion
        runtime: runtime
    }

    Window {
        id: viewport
        visible: true
        width: 1400
        height: 1850
        color: theme.background
        property real panelWidth: 960
        property real scaleForTest: 1
        property bool namesForTest: true
        property int actionActivations: 0
        property real zoomForTest: 1
        property var zoomBoundsForTest: ({
                min: 1,
                max: 10
            })
        property var overridesForTest: ({})

        Desktop.InputSettings {
            id: panel
            width: viewport.panelWidth
            runtime: runtime
            theme: theme
            motion: motion
            engaged: false
            zoom: viewport.zoomForTest
            zoomAvailable: true
            zoomBounds: viewport.zoomBoundsForTest
            overrides: viewport.overridesForTest
            bounds: ({
                    sensitivity: {
                        min: -1,
                        max: 1
                    },
                    repeat_rate: {
                        min: 20,
                        max: 80
                    },
                    repeat_delay: {
                        min: 150,
                        max: 1000
                    },
                    scroll_factor: {
                        min: 0.1,
                        max: 3
                    },
                    workspace_swipe_distance: {
                        min: 100,
                        max: 1000
                    }
                })
            values: ({
                    sensitivity: -0.24,
                    accel_profile: "adaptive",
                    repeat_rate: 47,
                    repeat_delay: 360,
                    natural_scroll: false,
                    tap_to_click: false,
                    scroll_factor: 1.15,
                    workspace_swipe_distance: 300
                })
            devices: ({
                    mice: ["Synthetic pointer"],
                    keyboards: ["Synthetic keyboard"],
                    touchpads: []
                })
        }

        property var declaredPreferences: ({
                level: 4,
                mode: "ordinary",
                tuning: {
                    attack: 0.4,
                    release: 0.7
                }
            })
        Desktop.PreferenceStore {
            id: preferences
            category: "SyntheticPreferenceTest"
            location: "file://" + Quickshell.env("HOME") + "/desktop-test-preferences.ini"
            defaults: viewport.declaredPreferences
            constraints: ({
                    level: {
                        min: 0,
                        max: 12,
                        integer: true
                    },
                    mode: {
                        values: ["ordinary", "quiet"]
                    }
                })
            objectConstraints: ({
                    tuning: {
                        attack: {
                            min: 0,
                            max: 1
                        },
                        release: {
                            min: 0,
                            max: 1
                        }
                    }
                })
        }

        // Real primitives, intentionally unrelated to current feature titles:
        // text scale, label visibility and readback are tested as contracts.
        Desktop.ShellAction {
            id: specimenAction
            x: 1070
            y: 40
            width: implicitWidth
            height: implicitHeight
            runtime: runtime
            theme: theme
            motion: motion
            compact: true
            horizontalCompact: true
            icon: "☆"
            title: "Synthetic action"
            actionId: "Fixture.action"
            readback: "62%"
            animateLayout: true
            onActivated: viewport.actionActivations++
        }
        Desktop.ShellAction {
            id: specimenSwitch
            x: 1070
            y: 470
            width: implicitWidth
            height: implicitHeight
            runtime: runtime
            theme: theme
            motion: motion
            compact: true
            horizontalCompact: true
            iconOnly: true
            switchControl: true
            title: "Synthetic capability toggle"
            readback: "Enabled"
            active: true
            shortcut: "SHIFT+P"
        }

        Desktop.ShellAction {
            id: descriptiveSwitch
            x: 1060
            y: 575
            width: 270
            height: implicitHeight
            runtime: runtime
            theme: theme
            motion: motion
            compact: true
            switchControl: true
            title: "Synthetic signal handling"
            subtitle: "Behaviour explained independently of the switch"
            active: true
            shortcut: "SHIFT+H"
        }

        Desktop.QuickSettingChip {
            id: specimenTile
            x: 1070
            y: 130
            width: 260
            height: 125
            runtime: runtime
            theme: theme
            motion: motion
            icon: "󰍛"
            title: "Synthetic capability"
            readback: "87%"
            actionId: "Fixture.toggle"
        }

        Desktop.ShellStepper {
            id: specimenStepper
            x: 1070
            y: 285
            width: 315
            runtime: runtime
            theme: theme
            motion: motion
            title: "Synthetic interval"
            readback: "7.25×"
            decreaseShortcut: "SHIFT+Q"
            increaseShortcut: "SHIFT+W"
        }

        // Animated presentation specimen uses real action primitives and the
        // same shared Motion object, without coupling to a current dashboard.
        Desktop.CenteredActionFlow {
            id: presentationFlow
            x: 880
            y: 800
            width: 480
            fillWidth: true
            spacing: theme.spacing2
            motion: motion
            Repeater {
                id: presentationActions
                model: ["First control", "Second option", "Third action", "Fourth setting", "Fifth toggle", "Sixth choice"]
                delegate: Desktop.ShellAction {
                    id: specimen
                    required property string modelData
                    required property int index
                    runtime: runtime
                    theme: theme
                    motion: motion
                    compact: true
                    horizontalCompact: true
                    iconOnly: true
                    iconHint: true
                    icon: "☆"
                    title: modelData
                    shortcut: "SHIFT+Q"
                    width: presentationFlow.actionWidth(specimen)
                    height: presentationFlow.rowHeight(specimen)
                }
            }
        }

        TestCase {
            id: driver
            name: "InputSettings"
            when: false
        }

        function verify(condition, message) {
            if (!condition) {
                console.error("INPUT_TEST_FAIL: " + message);
                Qt.exit(1);
                throw new Error(message);
            }
        }
        function descendants(item) {
            const items = [];
            for (const child of item.children || []) {
                items.push(child);
                items.push(...descendants(child));
            }
            return items;
        }
        function zoomCard() {
            return panel.children.find(item => item.title === "Zoom");
        }
        function visibleHints(item) {
            return descendants(item).filter(child => child.hasShortcut === true && child.shortcut === item.shortcut && child.visible && child.parent.visible);
        }
        function verifyActionHint(item, label) {
            const hints = visibleHints(item);
            verify(hints.length === 1, label + " exposes one shortcut");
            const position = hints[0].mapToItem(item, 0, 0);
            verify(position.x >= 0 && position.x + hints[0].width <= item.width + 1, label + " horizontal shortcut bounds (x=" + position.x + ", hintWidth=" + hints[0].width + ", itemWidth=" + item.width + ", implicitItemWidth=" + item.implicitWidth + ", fontScale=" + viewport.scaleForTest + ", named=" + viewport.namesForTest + ")");
            verify(position.y >= 0 && position.y + hints[0].height <= item.height + 1, label + " vertical shortcut bounds");
            verify(Math.abs(item.width - position.x - hints[0].width - (item.horizontalCompact ? item.horizontalPadding : theme.spacing2)) <= 2, label + " consistent trailing shortcut inset");
        }
        function slider(card) {
            return descendants(card).find(item => item.from !== undefined && item.to !== undefined && item.wheelStep !== undefined);
        }
        function section(name) {
            return descendants(panel).find(item => item.title === name);
        }

        function testLayout() {
            for (const width of [960, 670, 464]) {
                for (const scale of [1, 1.5, 2]) {
                    viewport.panelWidth = width;
                    viewport.scaleForTest = scale;
                    driver.wait(25);
                    for (const name of ["Input preferences", "Touchpad & gestures"]) {
                        const group = section(name);
                        verify(group !== undefined, name + " exists");
                        const heading = group.children[0];
                        const title = heading.children.find(item => item.text === name);
                        const trailing = heading.children.find(item => item !== title && item.width > 0 && item.height > 0);
                        verify(title !== undefined && trailing !== undefined, name + " visible header and metadata");
                        if (heading.stacked)
                            verify(trailing.y >= title.y + title.height - 1, name + " status overlaps title at " + width + " / " + scale);
                        verify(group.children[1].y >= heading.height - 1, name + " body overlaps header");
                    }
                    for (const card of descendants(panel).filter(item => item.resetTitle !== undefined && item.formattedValue !== undefined)) {
                        const children = descendants(card);
                        const name = children.find(item => item.text === card.title && item.visible);
                        const editor = children.find(item => item.inlineReadback === true && item.title === card.title);
                        const reset = children.find(item => item.title === "Reset" && item.trigger !== undefined);
                        verify(name && editor && reset, "numeric input identity, editor and compact reset remain available");
                        verify(reset.Accessible.name === card.resetTitle, "compact reset retains an explicit accessible name");
                        verify(reset.visible, card.title + " keeps its reset available in the layout");
                        verify(reset.enabled === card.resetAvailable, card.title + " reset activation follows the real override state");
                        for (const item of [name, editor, reset]) {
                            const origin = item.mapToItem(card, 0, 0);
                            verify(origin.x >= -1 && origin.x + item.width <= card.width + 1, card.title + " clips horizontally at " + width + " / " + scale);
                            verify(origin.y >= -1 && origin.y + item.height <= card.height + 1, card.title + " clips vertically at " + width + " / " + scale);
                        }
                        const namePos = name.mapToItem(card, 0, 0);
                        const editorPos = editor.mapToItem(card, 0, 0);
                        verify(namePos.x + name.width <= editorPos.x + 1 || namePos.y + name.height <= editorPos.y + 1, card.title + " overlaps its editor at " + width + " / " + scale);
                    }
                    verify(panel.implicitHeight > 0, "panel height");
                }
            }
            viewport.scaleForTest = 1;
            viewport.panelWidth = 960;
        }

        function testPointerAndKeyboard() {
            const zoom = zoomCard();
            verify(zoom !== undefined, "Zoom card exists");
            const track = slider(zoom);
            verify(track !== undefined, "Zoom uses a real slider");
            viewport.zoomBoundsForTest = {
                min: 2,
                max: 7
            };
            viewport.zoomForTest = 3;
            driver.wait(25);
            verify(zoom.minimum === 2 && zoom.maximum === 7, "Zoom limits come from live backend");
            verify(track.from === 2 && track.to === 7, "Slider consumes the same limits");

            const requests = [];
            const record = next => requests.push(next);
            zoom.valueCommitted.connect(record);
            try {
                verify(panel.handleKey(Qt.Key_L, Qt.NoModifier, false), "right navigation adjusts selected control");
                verify(requests.length === 1 && requests[0] === 3.25, "right adjusts immediately by the selected slider step");
                verify(panel.handleKey(Qt.Key_L, Qt.NoModifier, true), "held right navigation remains active");
                verify(requests.length === 2 && requests[1] === 3.5, "autorepeat advances the pending value, not the stale backend readback");
                zoom.keyboardTarget = NaN;
                const speed = descendants(panel).find(item => item.action === "InputSettings.speed");
                verify(speed !== undefined, "another numeric slider is available");
                verify(panel.handleKey(Qt.Key_J, Qt.NoModifier, false), "down selects next slider");
                verify(panel.selectedAction === speed.action && speed.selectedParameter, "selection follows vertical navigation");
                const speedRequests = [];
                const recordSpeed = next => speedRequests.push(next);
                speed.valueCommitted.connect(recordSpeed);
                try {
                    verify(panel.handleKey(Qt.Key_L, Qt.NoModifier, false), "right adjusts selected slider");
                    verify(speedRequests.length === 1 && speedRequests[0] > speed.value, "right changes the selected slider rather than Zoom");
                    verify(panel.handleKey(Qt.Key_K, Qt.NoModifier, false), "up returns to previous slider");
                    verify(panel.selectedAction === zoom.action && zoom.selectedParameter, "up restores Zoom selection");
                } finally {
                    speed.valueCommitted.disconnect(recordSpeed);
                    speed.keyboardTarget = NaN;
                }
                requests.length = 0;
                driver.mousePress(track, track.width * 0.15, track.height / 2);
                driver.mouseMove(track, track.width * 0.60, track.height / 2);
                verify(requests.length >= 2, "Zoom emits live adjustments while dragged");
                driver.mouseRelease(track, track.width * 0.80, track.height / 2);
                verify(requests.every(value => value >= zoom.minimum && value <= zoom.maximum), "Zoom drag stays inside declared limits");

                // A release back at the original value still has to undo a
                // live preview sent on press, even if no move event fires.
                requests.length = 0;
                viewport.zoomForTest = zoom.minimum;
                driver.wait(25);
                driver.mousePress(track, track.width * 0.80, track.height / 2);
                driver.mouseRelease(track, track.handleSize / 2, track.height / 2);
                verify(requests.length >= 2, "Press and return must send both preview and final value");
                verify(requests[requests.length - 1] === zoom.minimum, "Final zoom must match pointer release");
            } finally {
                zoom.valueCommitted.disconnect(record);
            }
            viewport.zoomBoundsForTest = {
                min: 1,
                max: 10
            };
            viewport.zoomForTest = 1;
        }

        function testInputPointerSelection() {
            const zoom = zoomCard();
            const speed = descendants(panel).find(item => item.action === "InputSettings.speed");
            verify(zoom && speed, "two independent parameters are present");
            panel.selectedAction = zoom.action;
            driver.wait(20);
            driver.mouseClick(speed, speed.width * 0.25, theme.spacing3 + 5);
            verify(panel.selectedAction === speed.action && speed.selectedParameter, "clicking the parameter body selects it without moving the slider");
            panel.selectedAction = zoom.action;
        }

        function testAnimatedLayoutRetarget() {
            const originalNames = viewport.namesForTest;
            const originalMotion = motion.sceneEnabled;
            motion.sceneEnabled = true;
            viewport.namesForTest = false;
            driver.wait(30);
            const compactWidth = presentationFlow.naturalWidth;
            viewport.namesForTest = true;
            driver.wait(30);
            const namedWidth = presentationFlow.naturalWidth;
            verify(namedWidth > compactWidth, "complete names require more width than their minimal counterparts");
            presentationFlow.width = (compactWidth + namedWidth) / 2;
            driver.wait(350);
            verify(presentationFlow.rows.length > 1, "Named layout uses the measured space instead of assuming a font or a panel width");
            viewport.namesForTest = false;
            driver.wait(35);
            verify(presentationFlow.moving, "changing action names animates the actual geometry");
            verify(presentationFlow.rows.length === 1, "Minimal uses its currently measured compact destination");
            for (let i = 0; i < presentationActions.count; i++) {
                const action = presentationActions.itemAt(i);
                verify(action && action.width > 0 && action.height > 0, "no action blanks during a transition");
                verify(Number.isFinite(action.x) && Number.isFinite(action.y), "animated geometry stays finite");
            }
            const beforeReverse = presentationActions.itemAt(5).y;
            viewport.namesForTest = true;
            driver.wait(35);
            verify(presentationFlow.moving, "a reverse transition retargets the painted state");
            verify(Math.abs(presentationActions.itemAt(5).y - beforeReverse) < presentationFlow.height, "reversal does not teleport an action");
            driver.wait(350);
            verify(!presentationFlow.moving && presentationFlow.rows.length > 1, "interrupted motion settles at the latest target");
            viewport.namesForTest = false;
            motion.sceneEnabled = false;
            driver.wait(30);
            verify(!presentationFlow.moving && presentationFlow.rows.length === 1, "reduced motion settles without a ghost transition");
            viewport.namesForTest = originalNames;
            presentationFlow.width = 480;
            motion.sceneEnabled = originalMotion;
        }

        function testSharedLabelMorphClock() {
            const originalNames = viewport.namesForTest;
            const originalMotion = motion.sceneEnabled;
            const originalWidth = presentationFlow.width;
            try {
                motion.sceneEnabled = true;
                viewport.namesForTest = true;
                presentationFlow.width = 930;
                driver.wait(350);
                motion.prepareLabelMorph();
                viewport.namesForTest = false;
                motion.commitLabelMorph();
                driver.wait(35);
                verify(presentationFlow.sharedLabelMorph, "action flow joins the shared label transaction");
                verify(Math.abs(presentationFlow.paintedProgress - motion.labelMorphProgress) < 0.001, "buttons use the shared painted phase");
                const beforeReverse = presentationActions.itemAt(4);
                // Retarget an in-flight label morph due to a real viewport
                // width change. Re-measurement must not reset its painted x.
                const beforeResize = beforeReverse.x;
                presentationFlow.width -= 24;
                verify(Math.abs(beforeReverse.x - beforeResize) < 1, "late destination geometry keeps the painted position");
                const oldX = beforeReverse.x;
                motion.prepareLabelMorph();
                viewport.namesForTest = true;
                motion.commitLabelMorph();
                verify(Math.abs(beforeReverse.x - oldX) < 1, "rapid reversal starts from the currently painted location");
                driver.wait(350);
                verify(!motion.labelMorphInProgress && !presentationFlow.moving, "the shared phase settles without a second animation");
                motion.sceneEnabled = false;
                motion.prepareLabelMorph();
                viewport.namesForTest = false;
                motion.commitLabelMorph();
                driver.wait(25);
                verify(!motion.labelMorphInProgress && !presentationFlow.moving, "reduced motion does not leave a pending layout");
            } finally {
                viewport.namesForTest = originalNames;
                viewport.panelWidth = 960;
                presentationFlow.width = originalWidth;
                motion.sceneEnabled = originalMotion;
            }
        }

        function testExactEntry() {
            const zoom = zoomCard();
            const editor = descendants(zoom).find(item => item.confirmable === true && item.title === "Zoom");
            verify(editor !== undefined, "Zoom exposes exact numeric editing");
            const namesBefore = viewport.namesForTest;
            const received = [];
            const record = next => received.push(next);
            zoom.valueCommitted.connect(record);
            try {
                // Exact-value confirmation is a small control inside the field,
                // independent of whether ordinary action labels are visible.
                viewport.namesForTest = true;
                editor.editText = "1.37";
                editor.beginEdit();
                driver.wait(40);
                const set = descendants(editor).find(item => item.Accessible?.name === "Set zoom" && item.visible && item.trigger !== undefined);
                verify(set !== undefined, "Accessible pointer confirmation exists");
                verify(set.effectiveIconOnly && set.width <= set.height + theme.spacing2, "Named mode keeps inline Set compact");
                driver.mouseClick(set, set.width / 2, set.height / 2);
                verify(received.length === 1 && received[0] === 1.37, "Clicking Set commits exact value");
                verify(!editor.editing, "Set closes editor");

                viewport.namesForTest = false;
                editor.editText = "17";
                editor.beginEdit();
                driver.wait(40);
                verify(set.visible && set.effectiveIconOnly && set.width <= set.height + theme.spacing2, "Minimal mode uses the same compact confirmation (visible=" + set.visible + ", iconOnly=" + set.effectiveIconOnly + ", width=" + set.width + ", height=" + set.height + ", spacing=" + theme.spacing2 + ")");
                driver.mouseClick(set, set.width / 2, set.height / 2);
                verify(received.length === 1, "Invalid value is not committed");
                verify(editor.editing && editor.errorText.length > 0, "Invalid entry stays open with an error");
                verify(editor.cancel(), "Escape-style cancellation works");
            } finally {
                viewport.namesForTest = namesBefore;
                zoom.valueCommitted.disconnect(record);
            }
        }

        function testSharedLabelPresentation() {
            // Mode visibility changes presentation only, not semantic action
            // names, canonical hints, or a live numerical readback.
            viewport.namesForTest = true;
            driver.wait(20);
            verify(!specimenAction.effectiveIconOnly, "Named mode renders full action names");
            verify(specimenTile.labelsVisible, "Named capability shows its name");
            verify(specimenAction.Accessible.name === "Synthetic action", "Semantic identity survives rendering");
            verify(specimenTile.supportingText === "87%", "Named readback remains independent of title");
            viewport.namesForTest = false;
            driver.wait(20);
            verify(specimenAction.effectiveIconOnly, "Minimal mode uses shared icon presentation");
            verify(!specimenTile.labelsVisible, "Minimal capability omits decorative name");
            verify(specimenTile.supportingText === "87%", "Minimal mode preserves live numeric state");
            verify(specimenAction.readback === "62%", "Compact action keeps its independent value");
            verify(specimenSwitch.switchControl && specimenSwitch.active, "Minimal retains the control as a checked switch");
            verify(!descriptiveSwitch.effectiveIconOnly, "Minimal retains the identity of a descriptive settings switch");
            verify(descriptiveSwitch.subtitle.length > 0 && descriptiveSwitch.active, "Minimal retains descriptive switch context and state");
            verify(descendants(descriptiveSwitch).some(item => item.text === descriptiveSwitch.subtitle && item.visible), "Minimal paints a settings switch description");
            verify(specimenAction.shortcut === runtime.shellHint("Fixture.action"), "Canonical action hint follows the fixture registry");
            verify(specimenTile.shortcut === runtime.shellHint("Fixture.toggle"), "Tile hint follows its independent canonical action");
            viewport.namesForTest = true;
            driver.wait(20);
            verify(specimenTile.labelsVisible && !specimenAction.effectiveIconOnly, "Reversal restores Named mode");
            verify(specimenSwitch.switchControl && !specimenSwitch.effectiveIconOnly, "Named retains switch anatomy while displaying its title");
            verify(specimenSwitch.inlineGlyphWidth >= theme.fontSize(40), "Named switch reserves its entire track beside the title");
            verify(specimenSwitch.Accessible.name === "Synthetic capability toggle", "Switch accessible semantics never depend on display density");
            verify(!descriptiveSwitch.effectiveIconOnly && descriptiveSwitch.Accessible.name === "Synthetic signal handling", "Named retains the identity of a descriptive switch");
            for (const scale of [1, 1.25, 1.5, 2]) {
                viewport.scaleForTest = scale;
                viewport.namesForTest = false;
                driver.wait(20);
                verify(specimenAction.effectiveIconOnly, "Minimal action at text scale " + scale);
                verify(specimenAction.readback === "62%" && specimenTile.supportingText === "87%" && specimenSwitch.readback === "Enabled", "Live values at scale " + scale);
                verify(specimenSwitch.switchControl && specimenSwitch.active, "Compact switch anatomy at text scale " + scale);
                verify(!descriptiveSwitch.effectiveIconOnly && descriptiveSwitch.subtitle.length > 0, "Descriptive settings switch survives Minimal at text scale " + scale);
                const description = descendants(descriptiveSwitch).find(item => item.text === descriptiveSwitch.subtitle && item.visible);
                verify(description !== undefined && !description.truncated, "Settings description wraps without eliding at text scale " + scale);
                verify(specimenAction.implicitWidth >= theme.minActionTarget, "Minimum action target at scale " + scale);
                viewport.namesForTest = true;
                driver.wait(20);
                verify(!specimenAction.effectiveIconOnly && specimenTile.labelsVisible, "Named action at scale " + scale);
                verify(specimenSwitch.switchControl && specimenSwitch.inlineGlyphWidth >= theme.fontSize(40), "Named switch anatomy at text scale " + scale);
                verify(!descriptiveSwitch.effectiveIconOnly && descriptiveSwitch.active, "Descriptive switch remains a switch in Named at text scale " + scale);
                verify(specimenAction.Accessible.name === "Synthetic action", "Accessible name at scale " + scale);
            }
            // The same reusable stepper must not lose a live value or clip
            // directional actions when Named requires a second row.
            for (const scale of [1, 1.25, 1.5, 2]) {
                viewport.scaleForTest = scale;
                for (const named of [true, false]) {
                    viewport.namesForTest = named;
                    for (const width of [280, 315, 450]) {
                        specimenStepper.width = width;
                        driver.wait(25);
                        const children = specimenStepper.children;
                        const down = children.find(item => item.title === "Decrease");
                        const up = children.find(item => item.title === "Increase");
                        const surface = children.find(item => item.Accessible?.name === "Synthetic interval, 7.25×");
                        verify(down !== undefined && up !== undefined && surface !== undefined, "stepper action and value identities");
                        verify(down.Accessible.name === "Decrease synthetic interval" && up.Accessible.name === "Increase synthetic interval", "Compact text preserves full semantic names");
                        verify(!down.inlineIconHint && !up.inlineIconHint, "Directional actions remain ordinary action tiles");
                        verifyActionHint(down, "Decrease");
                        verifyActionHint(up, "Increase");
                        verify(down.restingRadius === theme.radiusMedium && up.restingRadius === theme.radiusMedium, "Directional actions share the stepper corner treatment");
                        for (const item of [down, up, surface]) {
                            verify(item.x >= -0.01 && item.x + item.width <= specimenStepper.width + 0.01, "stepper content escapes " + width + " / " + scale + " / " + named);
                            verify(item.y >= -0.01 && item.y + item.height <= specimenStepper.height + 0.01, "stepper content height escapes " + width + " / " + scale + " / " + named);
                        }
                        verify(specimenStepper.readback === "7.25×", "changing presentation never loses the numeric readback");
                    }
                }
            }
            viewport.scaleForTest = 1;
            for (const named of [true, false]) {
                viewport.namesForTest = named;
                driver.wait(30);
                verifyActionHint(specimenAction, "Horizontal action in " + named);
            }
            viewport.namesForTest = true;
            specimenStepper.width = 315;
        }

        function testPreferenceStore() {
            preferences.resetAll();
            verify(!preferences.hasOverrides && preferences.value("level") === 4, "Preferences inherit a synthetic baseline");
            preferences.set("level", 9);
            verify(preferences.has("level") && preferences.value("level") === 9, "An explicit override takes effect");
            declaredPreferences = {
                level: 6,
                mode: "quiet",
                tuning: {
                    attack: 0.2,
                    release: 0.7
                }
            };
            verify(preferences.value("level") === 9 && preferences.value("mode") === "quiet", "Unspecified keys track changed declarations");
            preferences.reset("level");
            verify(preferences.value("level") === 6 && !preferences.hasOverrides, "Reset returns to the new declaration");
            preferences.setMany({
                level: -1,
                mode: "unknown",
                tuning: {
                    attack: 3
                }
            });
            verify(!preferences.hasOverrides, "Invalid values cannot become persisted overrides");
            preferences.setMany({
                level: 8,
                mode: "ordinary"
            });
            preferences.reset("level");
            verify(preferences.value("mode") === "ordinary" && preferences.hasOverrides, "Reset leaves unrelated overrides intact");
            preferences.resetAll();
            verify(!preferences.hasOverrides && preferences.value("mode") === "quiet", "Reset all restores the current declared baseline");
        }

        function testSharedConnectedPressDeformation() {
            // A grouped action still compresses on X and Y. Grouping changes
            // neighbour feedback, not whether the pressed surface deforms.
            specimenAction.connectedGroup = true;
            motion.sceneEnabled = true;
            viewport.namesForTest = true;
            driver.wait(25);
            const before = viewport.actionActivations;
            driver.mousePress(specimenAction, specimenAction.width / 2, specimenAction.height / 2);
            verify(viewport.actionActivations === before + 1, "Pointer activates once on press, not release");
            driver.wait(110);
            verify(specimenAction.visualPressed, "Grouped tile receives pointer press");
            verify(specimenAction.bodyScaleX < 0.999 && specimenAction.bodyScaleY < 0.999, "Grouped tile deforms on both axes");
            driver.mouseRelease(specimenAction, specimenAction.width / 2, specimenAction.height / 2);
            verify(viewport.actionActivations === before + 1, "Pointer release cannot duplicate activation");
            driver.wait(240);
            specimenAction.connectedGroup = false;
            motion.sceneEnabled = null;
        }

        function testDisconnectedDevices() {
            viewport.overridesForTest = {
                scroll_factor: 1.6
            };
            verify(panel.showTouchpad && !panel.hasTouchpad, "Saved touchpad controls remain available when unplugged");
            const scroll = descendants(panel).find(item => item.title === "Scroll speed");
            verify(scroll !== undefined && scroll.resetAvailable && !scroll.supported, "Saved touchpad value can be reset but not applied while disconnected");
            viewport.overridesForTest = {};
            driver.wait(25);
            verify(!panel.showTouchpad, "Irrelevant touchpad controls no longer occupy space");
        }

        Timer {
            interval: 450
            running: true
            onTriggered: {
                viewport.testLayout();
                viewport.testPointerAndKeyboard();
                viewport.testExactEntry();
                viewport.testInputPointerSelection();
                viewport.testAnimatedLayoutRetarget();
                viewport.testSharedLabelMorphClock();
                viewport.testDisconnectedDevices();
                viewport.testPreferenceStore();
                viewport.testSharedLabelPresentation();
                viewport.testSharedConnectedPressDeformation();
                console.log("INPUT_TEST_PASS: layout, keyboard, drag, exact pointer entry, validation, disconnected devices, shared action presentation persistent reset semantics and live readbacks");
                Qt.quit();
            }
        }
    }
}
