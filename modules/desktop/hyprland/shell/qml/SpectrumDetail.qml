pragma ComponentBehavior: Bound
import QtQuick
import "DesktopIcons.js" as DesktopIcons

Column {
    id: detail
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property AppearancePreferences appearance
    required property MusicReactiveState reactive

    readonly property var modeActions: [
        {
            value: "off",
            title: "Off",
            action: "SpectrumDetail.off"
        },
        {
            value: "bars",
            title: "Bars",
            action: "SpectrumDetail.bars"
        },
        {
            value: "curve",
            title: "Curve",
            action: "SpectrumDetail.curve"
        },
        {
            value: "radial",
            title: "Radial",
            action: "SpectrumDetail.radial"
        }
    ]
    property int previewIndex: 0
    readonly property int choiceCount: appearance.spectrumSurfaces.length
    readonly property var previewSurface: appearance.spectrumSurfaces[previewIndex] || null
    readonly property string previewKey: previewSurface?.key || ""

    function activateChoice(index: int): bool {
        const choice = surfaceChoices.itemAt(index) as ShellChoice;
        if (!choice)
            return false;
        choice.trigger();
        return true;
    }

    function chooseMode(index: int): bool {
        const choice = presentationChoices.itemAt(index) as ShellChoice;
        if (!choice)
            return false;
        choice.trigger();
        return true;
    }

    spacing: theme.spacing2

    ShellText {
        runtime: detail.runtime
        theme: detail.theme
        text: "Visualiser surfaces"
        textRole: ShellText.Section
    }

    Grid {
        id: surfaceGrid
        width: parent.width
        columns: width >= detail.theme.fontSize(650) ? 4 : 2
        spacing: detail.theme.spacing2

        Repeater {
            id: surfaceChoices
            model: detail.visible ? detail.appearance.spectrumSurfaces : []
            delegate: ShellChoice {
                required property int index
                required property var modelData
                width: Math.max(1, (surfaceGrid.width - surfaceGrid.spacing * (surfaceGrid.columns - 1)) / surfaceGrid.columns)
                height: Math.max(detail.theme.fontSize(68), implicitHeight)
                runtime: detail.runtime
                theme: detail.theme
                motion: detail.motion
                compact: true
                joined: false
                title: modelData.title
                subtitle: {
                    const mode = detail.appearance.spectrumPresentation(modelData.key);
                    return mode.charAt(0).toUpperCase() + mode.slice(1);
                }
                shortcut: detail.runtime.shellChoiceHint(index)
                active: detail.previewIndex === index
                Accessible.description: "Select " + modelData.title + " visualiser; " + subtitle
                onActivated: detail.previewIndex = index
            }
        }
    }

    Row {
        width: parent.width
        height: surfaceLabel.implicitHeight
        spacing: detail.theme.spacing2

        ShellText {
            id: surfaceLabel
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            runtime: detail.runtime
            theme: detail.theme
            text: "Presentation · " + (detail.previewSurface?.title || "")
            textRole: ShellText.Section
        }
    }

    Row {
        width: parent.width
        height: Math.max(detail.theme.minActionTarget, presentationChoices.itemAt(0)?.implicitHeight || 0)
        spacing: detail.theme.spacing1

        Repeater {
            id: presentationChoices
            model: detail.modeActions
            delegate: ShellChoice {
                required property int index
                required property var modelData
                width: Math.max(1, (detail.width - detail.theme.spacing1 * (presentationChoices.count - 1)) / presentationChoices.count)
                height: Math.max(detail.theme.minActionTarget, implicitHeight)
                runtime: detail.runtime
                theme: detail.theme
                motion: detail.motion
                horizontalCompact: true
                compact: true
                icon: DesktopIcons.spectrumGlyph(modelData.value)
                choices: presentationChoices
                choiceIndex: index
                title: modelData.title
                shortcut: detail.runtime.shellHint(modelData.action)
                active: detail.appearance.spectrumPresentation(detail.previewKey) === modelData.value
                Accessible.description: (detail.previewSurface?.title || "") + " · " + title
                onActivated: if (detail.previewSurface)
                    detail.appearance.setSpectrumPresentation(detail.previewKey, modelData.value)
            }
        }
    }
}
