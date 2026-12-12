pragma ComponentBehavior: Bound
import QtQuick

// Shared, data-driven feature header for detailed shell surfaces.
// Text always uses the configured mono face; tonal colours come from Theme.
ShellSurface {
    id: hero

    required property RuntimeConfig runtime

    // Quiet variant for detail views that need orientation without a hero banner.
    property bool quiet: true
    property string eyebrow: ""
    property string title: ""
    property string detail: ""
    property string glyph: "◇"
    property string glyphFont: runtime.fontMono
    property color glyphColor: theme.accent
    property alias actions: headerActions.actions

    // Measure the full action group and the title before choosing side-by-side
    // or a second row. Named controls never steal text or clip at the edge.
    TextMetrics {
        id: titleMetrics
        text: hero.title
        font.family: hero.runtime.fontMono
        font.pixelSize: hero.quiet ? hero.theme.fontDetailTitle : hero.theme.fontSubpanelTitle
        font.weight: Font.DemiBold
    }
    readonly property real actionsNaturalWidth: {
        const entries = headerActions.actions.filter(item => item.visible);
        return entries.reduce((sum, item) => sum + item.implicitWidth, 0) + Math.max(0, entries.length - 1) * theme.spacing2;
    }
    readonly property real minimumCopyWidth: (quiet ? theme.fontSize(26) : 68) + Math.max(theme.fontSize(160), titleMetrics.advanceWidth) + theme.spacing4 * 3
    readonly property bool actionsBelow: actionsNaturalWidth > 0 && actionsNaturalWidth + minimumCopyWidth > width
    // The action group changes rows when names are hidden or revealed. Keep
    // that relocation on the same painted phase as its child action flow;
    // changing the row decision must not teleport the entire group first.
    property bool labelPositionActive: false
    property real labelFromX: 0
    property real labelFromY: 0
    Connections {
        target: hero.motion
        function onLabelMorphStarting(): void {
            if (!hero.visible)
                return;
            hero.labelFromX = headerActions.x;
            hero.labelFromY = headerActions.y;
            hero.labelPositionActive = true;
        }
        function onLabelMorphFinished(): void {
            hero.labelPositionActive = false;
        }
    }
    // Natural layout must use the actions' destination height. Their painted
    // reveal height is animated and must not repeatedly retarget the hub.
    implicitHeight: actionsBelow ? Math.max(quiet ? 66 : 126, heroCopy.height + headerActions.implicitHeight + theme.spacing3 * 3) : Math.max(quiet ? 66 : 126, heroCopy.height + theme.spacing3 * 2, headerActions.implicitHeight + theme.spacing2 * 2)
    surfaceLayer: ShellSurface.Group
    luminous: !quiet
    luminousColor: hero.glyphColor
    fillColor: quiet ? "transparent" : theme.blend(theme.groupBase, hero.glyphColor, theme.dark ? 0.12 : 0.07)
    borderWidth: quiet ? 0 : theme.borderThin
    cornerRadius: theme.radiusLarge
    clip: true

    // Large state-derived glyph provides a clear identity without introducing
    // an extra illustration or independent backend for each detail panel.
    Text {
        anchors {
            right: parent.right
            bottom: parent.bottom
            rightMargin: hero.theme.spacing4
            bottomMargin: -hero.theme.spacing4
        }
        text: hero.glyph
        color: hero.theme.readableColor(hero.glyphColor, hero.theme.panelBase)
        opacity: 0.11
        font.family: hero.glyphFont
        font.pixelSize: hero.theme.fontSize(98)
        visible: !hero.quiet && hero.glyph.length > 0
    }

    ShellSurface {
        id: iconTile
        visible: !hero.quiet
        width: 68
        height: 68
        anchors {
            left: parent.left
            leftMargin: hero.theme.spacing4
            verticalCenter: heroCopy.verticalCenter
        }
        theme: hero.theme
        motion: hero.motion
        surfaceLayer: ShellSurface.Control
        cornerRadius: hero.theme.radiusMedium
        fillColor: Qt.rgba(hero.glyphColor.r, hero.glyphColor.g, hero.glyphColor.b, 0.19)

        Text {
            anchors.centerIn: parent
            text: hero.glyph
            color: hero.theme.readableColor(hero.glyphColor, hero.theme.panelBase)
            font.family: hero.glyphFont
            font.pixelSize: hero.theme.fontSize(35)
        }
    }

    Text {
        id: quietGlyph
        visible: hero.quiet
        width: hero.theme.fontSize(26)
        anchors {
            left: parent.left
            leftMargin: hero.theme.spacing4 + hero.theme.spacing2
            verticalCenter: heroCopy.verticalCenter
        }
        text: hero.glyph
        color: hero.theme.readableColor(hero.glyphColor, hero.theme.panelBase)
        font.family: hero.glyphFont
        font.pixelSize: hero.theme.fontSize(25)
    }

    CenteredActionFlow {
        id: headerActions
        motion: hero.motion
        width: hero.actionsBelow ? Math.max(1, hero.width - hero.theme.spacing4 * 2) : hero.actionsNaturalWidth
        readonly property real destinationX: hero.actionsBelow ? hero.theme.spacing4 : Math.max(0, hero.width - width - hero.theme.spacing3)
        readonly property real destinationY: hero.actionsBelow ? heroCopy.y + heroCopy.height + hero.theme.spacing3 : Math.max(hero.theme.spacing2, (hero.height - implicitHeight) / 2)
        x: hero.labelPositionActive ? hero.labelFromX + (destinationX - hero.labelFromX) * hero.motion.labelMorphProgress : destinationX
        y: hero.labelPositionActive ? hero.labelFromY + (destinationY - hero.labelFromY) * hero.motion.labelMorphProgress : destinationY
        spacing: hero.theme.spacing2
    }

    Column {
        id: heroCopy
        anchors {
            left: hero.quiet ? quietGlyph.right : iconTile.right
            // Size the copy against the destination row, not the action
            // group's moving painted x position. Otherwise text reflows on
            // every animation frame and repeatedly retargets the panel.
            right: parent.right
            leftMargin: hero.quiet ? hero.theme.spacing2 : hero.theme.spacing4
            rightMargin: hero.actionsBelow || hero.actionsNaturalWidth === 0 ? hero.theme.spacing4 : hero.actionsNaturalWidth + hero.theme.spacing3 * 2
        }
        y: hero.actionsBelow ? hero.theme.spacing3 : Math.max(hero.theme.spacing3, (hero.height - height) / 2)
        spacing: hero.quiet ? hero.theme.spacing1 : hero.theme.spacing2

        ShellText {
            width: parent.width
            runtime: hero.runtime
            theme: hero.theme
            visible: !hero.quiet
            text: hero.eyebrow.toUpperCase()
            color: hero.theme.readableColor(hero.glyphColor, hero.theme.panelBase)
            font.pixelSize: hero.theme.fontPanelEyebrow
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }

        ShellText {
            width: parent.width
            runtime: hero.runtime
            theme: hero.theme
            text: hero.title
            color: hero.theme.textStrong
            font.pixelSize: hero.quiet ? hero.theme.fontDetailTitle : hero.theme.fontSubpanelTitle
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
        }

        ShellText {
            width: parent.width
            runtime: hero.runtime
            theme: hero.theme
            text: hero.detail
            color: hero.theme.textMuted
            font.pixelSize: hero.theme.fontSupporting
            wrapMode: Text.WordWrap
        }
    }
}
