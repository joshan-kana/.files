pragma ComponentBehavior: Bound
import QtQuick

FocusScope {
    id: details
    required property var panel
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    readonly property var record: panel.detailData
    signal backRequested

    property int selectedIndex: 0
    property int revealedIndex: -1
    Connections {
        target: details.panel
        function onDetailDataChanged(): void {
            details.selectedIndex = 0;
            details.revealedIndex = -1;
            scroll.contentY = 0;
        }
    }

    function handleKey(event: var): void {
        if (event.isAutoRepeat && [Qt.Key_Escape, Qt.Key_Return, Qt.Key_Enter, Qt.Key_C, Qt.Key_R].includes(event.key)) {
            event.accepted = true;
            return;
        }
        const count = details.record ? details.record.fields.length : 0;
        if (event.key === Qt.Key_Escape) {
            backRequested();
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down || event.key === Qt.Key_K || event.key === Qt.Key_Up) {
            if (count > 1) {
                const direction = event.key === Qt.Key_J || event.key === Qt.Key_Down ? 1 : -1;
                selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + direction));
                revealedIndex = -1;
                const row = fieldRepeater.itemAt(selectedIndex);
                if (row)
                    scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, row.y));
            } else {
                const direction = event.key === Qt.Key_J || event.key === Qt.Key_Down ? 75 : -75;
                scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, scroll.contentY + direction));
            }
        } else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
            scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, scroll.contentY + (event.key === Qt.Key_PageDown ? scroll.height : -scroll.height)));
        } else if (count > 0 && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_C)) {
            details.panel.copyField(details.panel.detailEntry, details.record.fields[selectedIndex].key, true);
        } else if (count > 0 && event.key === Qt.Key_R) {
            if (details.record.fields[selectedIndex].concealed)
                revealedIndex = revealedIndex === selectedIndex ? -1 : selectedIndex;
        } else {
            return;
        }
        event.accepted = true;
    }

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: event => details.handleKey(event)

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: body
            width: scroll.width
            spacing: details.theme.spacing3

            Row {
                width: parent.width
                spacing: details.theme.spacing3
                ShellAction {
                    id: backAction
                    runtime: details.runtime
                    theme: details.theme
                    motion: details.motion
                    compact: true
                    title: "Back"
                    icon: "󰁍"
                    onActivated: details.backRequested()
                }
                Column {
                    width: Math.max(1, parent.width - backAction.width - parent.spacing)
                    spacing: details.theme.spacing1
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: details.record ? details.record.name : "Loading record…"
                        font.family: details.runtime.fontSans
                        font.pixelSize: details.theme.fontSize(20)
                        font.weight: Font.DemiBold
                        color: details.theme.textStrong
                    }
                    Text {
                        text: details.record ? details.record.kind : ""
                        font.family: details.runtime.fontMono
                        font.pixelSize: details.theme.fontSize(12)
                        color: details.theme.textMuted
                    }
                }
            }

            Text {
                width: parent.width
                text: "J/K Select · Enter Copy · R Reveal · PgUp/PgDn Scroll · Esc Back"
                color: details.theme.textMuted
                font.family: details.runtime.fontMono
                font.pixelSize: details.theme.fontSize(11)
                wrapMode: Text.WordWrap
            }

            Repeater {
                id: fieldRepeater
                model: details.record ? details.record.fields : []
                delegate: ShellSurface {
                    id: fieldCard
                    required property var modelData
                    required property int index
                    selected: details.selectedIndex === index
                    width: body.width
                    height: fieldBody.implicitHeight + details.theme.spacing4 * 2
                    theme: details.theme
                    motion: details.motion
                    surfaceLayer: ShellSurface.Control
                    cornerRadius: details.theme.radiusMedium
                    readonly property bool revealed: details.revealedIndex === index
                    Column {
                        id: fieldBody
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: details.theme.spacing4
                        }
                        spacing: details.theme.spacing2
                        Row {
                            width: parent.width
                            spacing: details.theme.spacing2
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: fieldCard.modelData.name
                                width: Math.max(1, parent.width - copyAction.width - revealAction.width - parent.spacing * 2)
                                color: details.theme.textMuted
                                font.family: details.runtime.fontSans
                                font.pixelSize: details.theme.fontSize(13)
                                elide: Text.ElideRight
                            }
                            ShellAction {
                                id: revealAction
                                visible: !!fieldCard.modelData.concealed
                                width: visible ? 88 : 0
                                height: 32
                                compact: true
                                runtime: details.runtime
                                theme: details.theme
                                motion: details.motion
                                title: fieldCard.revealed ? "Hide" : "Reveal"
                                icon: fieldCard.revealed ? "󰈈" : "󰈉"
                                onActivated: details.revealedIndex = fieldCard.revealed ? -1 : fieldCard.index
                            }
                            ShellAction {
                                id: copyAction
                                width: 88
                                height: 32
                                compact: true
                                runtime: details.runtime
                                theme: details.theme
                                motion: details.motion
                                title: "Copy"
                                icon: "󰆏"
                                onActivated: details.panel.copyField(details.panel.detailEntry, fieldCard.modelData.key, true)
                            }
                        }
                        TextEdit {
                            width: parent.width
                            text: fieldCard.modelData.concealed && !fieldCard.revealed ? "••••••••" : fieldCard.modelData.value
                            textFormat: TextEdit.PlainText
                            readOnly: true
                            selectByMouse: true
                            Keys.onPressed: event => details.handleKey(event)
                            wrapMode: TextEdit.WrapAnywhere
                            color: details.theme.textStrong
                            font.family: details.runtime.fontMono
                            font.pixelSize: details.theme.fontSize(13)
                        }
                    }
                }
            }
        }
    }
}
