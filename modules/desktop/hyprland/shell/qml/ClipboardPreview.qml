import QtQuick
import Quickshell

ShellSurface {
    id: root
    required property var panel
    required property RuntimeConfig runtime
    anchors.fill: parent
    surfaceLayer: ShellSurface.Group
    cornerRadius: root.theme.radiusMedium
    clip: true

    Column {
        anchors {
            fill: parent
            margins: root.theme.spacing4
        }
        spacing: root.theme.spacing3

        ShellText {
            width: parent.width
            runtime: root.runtime
            theme: root.theme
            text: root.panel.currentEntry ? (root.panel.currentEntry.pinned ? "PINNED · " : "") + root.panel.currentEntry.kind : "SELECTED ITEM"
            color: root.theme.readableRoleColor("clipboard")
            font.pixelSize: root.theme.fontSize(12)
            font.weight: Font.DemiBold
        }

        ShellSurface {
            width: parent.width
            height: Math.max(80, parent.height - root.theme.fontSize(70))
            theme: root.theme
            motion: root.motion
            surfaceLayer: ShellSurface.Control
            cornerRadius: root.theme.radiusMedium
            clip: true

            Flickable {
                id: previewScroll
                anchors {
                    fill: parent
                    margins: root.theme.spacing3
                }
                visible: !!root.panel.currentEntry && root.panel.currentEntry.kind === "TEXT"
                contentHeight: previewText.implicitHeight
                contentWidth: width
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Text {
                    id: previewText
                    width: previewScroll.width
                    text: root.panel.selectedText
                    wrapMode: Text.WrapAnywhere
                    color: root.theme.textStrong
                    font.family: root.runtime.fontMono
                    font.pixelSize: root.theme.fontSize(12)
                    textFormat: Text.PlainText
                }
            }

            Image {
                anchors {
                    fill: parent
                    margins: root.theme.spacing2
                }
                visible: !!root.panel.currentEntry && root.panel.currentEntry.kind === "IMAGE" && root.panel.previewImagePath.length > 0
                source: root.panel.previewImagePath.length > 0 ? "file://" + root.panel.previewImagePath : ""
                asynchronous: true
                cache: false
                fillMode: Image.PreserveAspectFit
            }

            ShellText {
                anchors.centerIn: parent
                width: parent.width - root.theme.spacing5 * 2
                visible: !!root.panel.currentEntry && root.panel.currentEntry.kind !== "TEXT" && root.panel.previewImagePath.length === 0
                text: root.panel.currentEntry && root.panel.currentEntry.kind === "IMAGE" ? root.panel.previewFailed ? "Image preview unavailable" : "Loading image preview…" : "No preview available"
                runtime: root.runtime
                theme: root.theme
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                color: root.theme.textMuted
            }
        }
    }
}
