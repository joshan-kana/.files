import QtQuick

Column {
    id: root

    required property RuntimeConfig runtime
    required property Theme theme

    property string title: ""
    property string detail: ""
    property bool emphasized: false
    property var hints: []
    property alias actions: headerActions.data
    default property alias contentData: body.data

    width: parent ? parent.width : implicitWidth
    spacing: theme.spacing2

    // Shared measured header: labels and hints share a baseline when they fit,
    // otherwise the complete right-hand group moves below without clipping.
    Item {
        id: heading
        width: parent.width
        readonly property bool hasActions: headerActions.implicitWidth > 0
        readonly property real namedActionWidth: {
            const items = headerActions.children.filter(item => item.visible && item.implicitWidth > 0);
            return items.reduce((sum, item) => sum + Math.max(item.namedLayoutWidth === undefined ? item.implicitWidth : item.namedLayoutWidth, item.implicitWidth), 0) + Math.max(0, items.length - 1) * root.theme.spacing1;
        }
        readonly property bool hasHints: !hasActions && root.hints.some(hint => hint.visible !== false)
        readonly property bool hasDetail: !hasActions && !hasHints && root.detail.length > 0
        readonly property bool hasTrailing: hasActions || hasHints || hasDetail
        readonly property real trailingDesired: hasActions ? namedActionWidth : hasHints ? headerHints.oneLineWidth : hasDetail ? detailMeasure.advanceWidth : 0
        readonly property bool stacked: hasTrailing && titleMeasure.advanceWidth + trailingDesired + root.theme.spacing2 > width
        readonly property real trailingHeight: Math.max(hasActions ? headerActions.implicitHeight : 0, hasHints ? headerHints.implicitHeight : 0, hasDetail ? detailText.contentHeight : 0)
        height: stacked ? titleText.height + root.theme.spacing1 + rightContent.height : Math.max(titleText.height, rightContent.height)

        TextMetrics {
            id: titleMeasure
            font: titleText.font
            text: root.title
        }

        TextMetrics {
            id: detailMeasure
            font: detailText.font
            text: root.detail
        }

        ShellText {
            id: titleText
            y: heading.stacked ? 0 : Math.max(0, (heading.height - height) / 2)
            width: heading.stacked || !heading.hasTrailing ? heading.width : Math.max(1, heading.width - heading.trailingDesired - root.theme.spacing2)
            runtime: root.runtime
            theme: root.theme
            text: root.title
            color: root.emphasized ? theme.readableColor(theme.commandColor, theme.panelBase) : theme.textStrong
            font.pixelSize: theme.fontSection
            font.weight: Font.DemiBold
            font.letterSpacing: 0
            wrapMode: Text.WordWrap
        }

        Item {
            id: rightContent
            x: heading.stacked ? 0 : heading.width - width
            y: heading.stacked ? titleText.height + root.theme.spacing1 : Math.max(0, (heading.height - height) / 2)
            width: heading.stacked ? heading.width : heading.trailingDesired
            height: heading.trailingHeight

            ShellText {
                id: detailText
                anchors.verticalCenter: parent.verticalCenter
                visible: heading.hasDetail
                width: parent.width
                horizontalAlignment: heading.stacked ? Text.AlignLeft : Text.AlignRight
                wrapMode: Text.WordWrap
                runtime: root.runtime
                theme: root.theme
                text: root.detail
                color: theme.textMuted
                font.pixelSize: theme.fontSupporting
            }

            KeyHintStrip {
                id: headerHints
                visible: heading.hasHints
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                runtime: root.runtime
                theme: root.theme
                hints: root.hints
                trailing: true
            }

            Item {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: heading.hasActions ? heading.namedActionWidth : 0
                height: headerActions.implicitHeight
                Row {
                    id: headerActions
                    anchors.centerIn: parent
                    spacing: root.theme.spacing1
                }
            }
        }
    }

    Column {
        id: body
        width: parent.width
        spacing: root.theme.spacing2
    }
}
