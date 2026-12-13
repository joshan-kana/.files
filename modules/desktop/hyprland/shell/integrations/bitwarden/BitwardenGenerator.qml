pragma ComponentBehavior: Bound
import QtQuick
import "../../qml"

FocusScope {
    id: generator
    required property var panel
    required property var runtime
    required property var theme
    required property var motion

    signal backRequested

    readonly property var options: panel.generatorOptions
    readonly property var controls: panel.generatorReady ? options.kind === "password" ? [
        {
            key: "length",
            title: "Length",
            type: "range",
            min: 5,
            max: 128
        },
        {
            key: "uppercase",
            title: "Uppercase letters",
            type: "toggle"
        },
        {
            key: "lowercase",
            title: "Lowercase letters",
            type: "toggle"
        },
        {
            key: "number",
            title: "Numbers",
            type: "toggle"
        },
        {
            key: "special",
            title: "Special characters",
            type: "toggle"
        },
        {
            key: "ambiguous",
            title: "Avoid ambiguous characters",
            type: "toggle"
        },
        {
            key: "minNumber",
            title: "Minimum numbers",
            type: "range",
            min: 0,
            max: Math.min(20, options.length - options.minSpecial),
            enabled: options.number
        },
        {
            key: "minSpecial",
            title: "Minimum special characters",
            type: "range",
            min: 0,
            max: Math.min(20, options.length - options.minNumber),
            enabled: options.special
        }
    ] : [
        {
            key: "words",
            title: "Words",
            type: "range",
            min: 3,
            max: 20
        },
        {
            key: "separator",
            title: "Word separator",
            type: "cycle"
        },
        {
            key: "capitalize",
            title: "Capitalize words",
            type: "toggle"
        },
        {
            key: "includeNumber",
            title: "Include a number",
            type: "toggle"
        }
    ] : []

    property Item focusedParameter: null
    function releaseParameterFocus(): bool {
        const target = focusedParameter;
        if (!target || !target.activeFocus)
            return false;
        target.focus = false;
        generator.forceActiveFocus();
        return true;
    }

    property int selectedIndex: 0
    readonly property var selectableIndices: controls.map((control, index) => toggleAvailable(control) ? index : -1).filter(index => index >= 0)
    onSelectableIndicesChanged: {
        if (!selectableIndices.includes(selectedIndex) && selectableIndices.length > 0)
            selectedIndex = selectableIndices.find(index => index > selectedIndex) ?? selectableIndices[selectableIndices.length - 1];
    }
    property bool revealed: false
    readonly property string activeKind: generator.options.kind || ""

    onActiveKindChanged: {
        selectedIndex = 0;
        Qt.callLater(() => scroll.contentY = 0);
    }
    onSelectedIndexChanged: Qt.callLater(() => {
        const row = controlsRepeater.itemAt(selectedIndex);
        if (!row)
            return;
        const top = row.y;
        const bottom = top + row.height;
        scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, top < scroll.contentY ? top : bottom > scroll.contentY + scroll.height ? bottom - scroll.height : scroll.contentY));
    })
    readonly property var separators: ["-", "_", ".", "space", "empty"]

    Connections {
        target: generator.panel
        function onGeneratorValueChanged(): void {
            generator.revealed = false;
        }
    }

    function separatorLabel(value: string): string {
        return ({
                "-": "Dash (–)",
                "_": "Underscore (_)",
                ".": "Period (.)",
                space: "Space",
                empty: "None"
            })[value] || value;
    }

    function valueLabel(control: var): string {
        if (!generator.panel.generatorReady)
            return "";
        const value = generator.options[control.key];
        return control.type === "toggle" ? value ? "On" : "Off" : control.type === "cycle" ? separatorLabel(value) : String(value);
    }

    function update(key: string, value: var): void {
        if (!generator.panel.generatorReady || generator.panel.generatorBusy)
            return;
        if (value === false && ["uppercase", "lowercase", "number", "special"].includes(key) && !["uppercase", "lowercase", "number", "special"].some(other => other !== key && generator.options[other]))
            return;
        const next = Object.assign({}, generator.options, {
            [key]: value
        });
        if (key === "length") {
            next.minNumber = Math.min(next.minNumber, Math.max(0, value - next.minSpecial));
            next.minSpecial = Math.min(next.minSpecial, value - next.minNumber);
        }
        if (key === "number" && value === false)
            next.minNumber = 0;
        if (key === "special" && value === false)
            next.minSpecial = 0;
        generator.panel.setGeneratorOptions(next);
    }

    function moveSelection(direction: int): void {
        const candidates = selectableIndices.filter(index => direction > 0 ? index > selectedIndex : index < selectedIndex);
        if (candidates.length > 0)
            selectedIndex = direction > 0 ? candidates[0] : candidates[candidates.length - 1];
    }

    function toggleAvailable(control: var): bool {
        return control.enabled !== false && (control.type !== "toggle" || !["uppercase", "lowercase", "number", "special"].includes(control.key) || !options[control.key] || ["uppercase", "lowercase", "number", "special"].some(key => key !== control.key && options[key]));
    }

    function adjust(index: int, direction: int): void {
        const control = controls[index];
        if (!control || control.enabled === false)
            return;
        const current = options[control.key];
        if (control.type === "toggle")
            update(control.key, direction > 0);
        else if (control.type === "cycle") {
            const i = separators.indexOf(current);
            update(control.key, separators[(i + direction + separators.length) % separators.length]);
        } else
            update(control.key, Math.max(control.min, Math.min(control.max, current + direction)));
    }

    function handleKey(event: var): void {
        const modifiers = event.modifiers || Qt.NoModifier;
        const matching = action => generator.runtime.shellMatchesHint(action, event.key, modifiers);
        const escape = event.key === generator.runtime.shellKeyCode("palette", "Escape");
        const generate = matching("BitwardenGenerator.generate");
        const copy = matching("BitwardenGenerator.copy");
        const reveal = matching("BitwardenGenerator.reveal");
        const mode = matching("BitwardenGenerator.mode");
        if (escape || generate || copy || reveal || mode) {
            if (!event.isAutoRepeat) {
                if (escape) {
                    if (!generator.releaseParameterFocus())
                        backRequested();
                } else if (generate)
                    generator.panel.generateValue();
                else if (copy)
                    generator.panel.copyGenerated();
                else if (reveal)
                    generator.revealed = !generator.revealed;
                else if (mode)
                    generator.update("kind", generator.options.kind === "password" ? "passphrase" : "password");
            }
        } else if (generator.runtime.shellNavigates("palette", "down", event.key, "all", modifiers)) {
            moveSelection(1);
        } else if (generator.runtime.shellNavigates("palette", "up", event.key, "all", modifiers)) {
            moveSelection(-1);
        } else if (generator.runtime.shellNavigates("palette", "left", event.key, "all", modifiers)) {
            adjust(selectedIndex, -1);
        } else if (generator.runtime.shellNavigates("palette", "right", event.key, "all", modifiers)) {
            adjust(selectedIndex, 1);
        } else if (matching("BitwardenGenerator.activate")) {
            const control = controls[selectedIndex];
            if (control && toggleAvailable(control) && (!event.isAutoRepeat || control.type === "range"))
                adjust(selectedIndex, control.type === "toggle" ? options[control.key] ? -1 : 1 : 1);
        } else {
            return;
        }
        event.accepted = true;
    }

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => generator.handleKey(event)

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: width
        contentHeight: body.implicitHeight

        Column {
            id: body
            width: scroll.width
            spacing: generator.theme.spacing3

            Row {
                width: parent.width
                spacing: generator.theme.spacing2

                Text {
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    text: generator.options.kind === "passphrase" ? "Passphrase generator" : "Password generator"
                    font.family: generator.runtime.fontSans
                    font.pixelSize: generator.theme.fontSize(20)
                    font.weight: Font.DemiBold
                    color: generator.theme.textStrong
                }
            }

            Row {
                width: parent.width
                spacing: generator.theme.spacing2
                Repeater {
                    model: [
                        {
                            key: "password",
                            title: "Password"
                        },
                        {
                            key: "passphrase",
                            title: "Passphrase"
                        }
                    ]
                    delegate: ShellAction {
                        required property var modelData
                        width: (body.width - generator.theme.spacing2) / 2
                        height: 50
                        runtime: generator.runtime
                        theme: generator.theme
                        motion: generator.motion
                        title: modelData.title
                        actionId: generator.options.kind === modelData.key ? "" : "BitwardenGenerator.mode"
                        active: generator.options.kind === modelData.key
                        enabled: generator.panel.generatorReady && !generator.panel.generatorBusy
                        compact: true
                        onActivated: generator.update("kind", modelData.key)
                    }
                }
            }

            ShellSurface {
                id: output
                width: parent.width
                height: 144
                theme: generator.theme
                motion: generator.motion
                surfaceLayer: ShellSurface.Group
                cornerRadius: generator.theme.radiusLarge

                Column {
                    anchors.fill: parent
                    anchors.margins: generator.theme.spacing4
                    spacing: generator.theme.spacing2

                    Text {
                        width: parent.width
                        text: generator.panel.generatorBusy ? "GENERATING" : generator.panel.generatorMessage || (generator.panel.generatorReady ? "GENERATE A NEW VALUE" : "LOADING GENERATOR")
                        font.family: generator.runtime.fontMono
                        font.pixelSize: generator.theme.fontSize(11)
                        color: generator.theme.textMuted
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideMiddle
                        font.family: generator.runtime.fontMono
                        font.pixelSize: generator.theme.fontSize(16)
                        color: generator.theme.textStrong
                        text: !generator.panel.generatorValue ? "••••••••••••••••" : generator.revealed ? generator.panel.generatorValue : "●".repeat(Math.min(40, generator.panel.generatorValue.length))
                    }
                    Row {
                        width: parent.width
                        spacing: generator.theme.spacing2
                        ShellAction {
                            width: (parent.width - generator.theme.spacing2 * 2) / 3
                            height: 44
                            compact: true
                            runtime: generator.runtime
                            theme: generator.theme
                            motion: generator.motion
                            title: "Reveal"
                            actionId: "BitwardenGenerator.reveal"
                            icon: generator.revealed ? "󰈈" : "󰈉"
                            enabled: generator.panel.generatorValue.length > 0
                            onActivated: generator.revealed = !generator.revealed
                        }
                        ShellAction {
                            width: (parent.width - generator.theme.spacing2 * 2) / 3
                            height: 44
                            compact: true
                            runtime: generator.runtime
                            theme: generator.theme
                            motion: generator.motion
                            title: "Regenerate"
                            icon: "󰑐"
                            enabled: generator.panel.generatorReady && !generator.panel.generatorBusy
                            actionId: "BitwardenGenerator.generate"
                            onActivated: generator.panel.generateValue()
                        }
                        ShellAction {
                            width: (parent.width - generator.theme.spacing2 * 2) / 3
                            height: 44
                            compact: true
                            runtime: generator.runtime
                            theme: generator.theme
                            motion: generator.motion
                            title: "Copy"
                            icon: "󰆏"
                            actionId: "BitwardenGenerator.copy"
                            enabled: generator.panel.generatorValue.length > 0 && !generator.panel.generatorBusy
                            onActivated: generator.panel.copyGenerated()
                        }
                    }
                }
            }

            Repeater {
                id: controlsRepeater
                model: generator.controls
                delegate: ShellSurface {
                    id: control
                    required property var modelData
                    required property int index
                    width: body.width
                    height: 76
                    selected: generator.selectedIndex === index && generator.toggleAvailable(control.modelData)
                    theme: generator.theme
                    motion: generator.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: generator.theme.radiusMedium

                    Row {
                        id: controlRow
                        anchors.fill: parent
                        anchors.margins: generator.theme.spacing3
                        spacing: generator.theme.spacing2

                        Column {
                            id: fieldLabel
                            width: control.modelData.type === "toggle" ? Math.max(1, controlRow.width - controlRow.spacing - 110) : Math.max(1, controlRow.width * 0.46)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: generator.theme.spacing1
                            Text {
                                width: parent.width
                                text: control.modelData.title
                                font.family: generator.runtime.fontSans
                                font.pixelSize: generator.theme.fontSize(13)
                                color: generator.theme.textStrong
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: generator.valueLabel(control.modelData)
                                visible: control.modelData.type !== "cycle"
                                font.family: generator.runtime.fontMono
                                font.pixelSize: generator.theme.fontSize(12)
                                color: generator.theme.textMuted
                            }
                        }
                        ShellSlider {
                            id: rangeSlider
                            anchors.verticalCenter: parent.verticalCenter
                            focusReturnTarget: generator
                            onActiveFocusChanged: {
                                if (activeFocus)
                                    generator.focusedParameter = rangeSlider;
                                else if (generator.focusedParameter === rangeSlider)
                                    generator.focusedParameter = null;
                            }
                            width: Math.max(1, controlRow.width - controlRow.spacing - fieldLabel.width)
                            height: 36
                            visible: control.modelData.type === "range"
                            enabled: generator.panel.generatorReady && !generator.panel.generatorBusy && control.modelData.enabled !== false
                            theme: generator.theme
                            motion: generator.motion
                            from: typeof control.modelData.min === "number" ? control.modelData.min : 0
                            to: typeof control.modelData.max === "number" ? control.modelData.max : 1
                            value: generator.panel.generatorReady && control.modelData.type === "range" && typeof generator.options[control.modelData.key] === "number" ? generator.options[control.modelData.key] : 0
                            wheelStep: 1
                            accessibleName: control.modelData.title
                            onInteractionStarted: generator.selectedIndex = control.index
                            onValueRequested: value => generator.update(control.modelData.key, Math.round(value))
                        }
                        ShellAction {
                            anchors.verticalCenter: parent.verticalCenter
                            width: control.modelData.type === "toggle" ? 110 : Math.max(1, controlRow.width - controlRow.spacing - fieldLabel.width)
                            height: 44
                            visible: control.modelData.type !== "range"
                            enabled: generator.panel.generatorReady && !generator.panel.generatorBusy && generator.toggleAvailable(control.modelData)
                            runtime: generator.runtime
                            theme: generator.theme
                            motion: generator.motion
                            compact: true
                            switchControl: control.modelData.type === "toggle"
                            iconOnly: control.modelData.type === "toggle"
                            active: control.modelData.type === "toggle" && generator.options[control.modelData.key] === true
                            title: control.modelData.type === "toggle" ? "" : generator.valueLabel(control.modelData)
                            Accessible.name: control.modelData.title
                            onActivated: {
                                generator.selectedIndex = control.index;
                                const field = control.modelData;
                                generator.adjust(control.index, field.type === "toggle" ? generator.options[field.key] ? -1 : 1 : 1);
                            }
                        }
                    }

                    KeyHint {
                        z: 2
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: generator.theme.spacing1
                        runtime: generator.runtime
                        theme: generator.theme
                        compact: true
                        actionId: "BitwardenGenerator.activate"
                        shortcut: generator.selectedIndex === control.index ? generator.runtime.shellHint("BitwardenGenerator.activate") : ""
                        available: generator.toggleAvailable(control.modelData) && !generator.panel.generatorBusy
                    }
                }
            }
        }
    }
}
