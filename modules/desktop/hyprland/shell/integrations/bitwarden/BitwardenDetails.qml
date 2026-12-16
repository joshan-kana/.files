pragma ComponentBehavior: Bound
import QtQuick

import "../../qml"

FocusScope {
    id: details
    required property var panel
    required property var runtime
    required property var theme
    required property var motion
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
        const modifier = event.modifiers || Qt.NoModifier;
        if (event.isAutoRepeat && (event.key === details.runtime.shellKeyCode("palette", "Escape") || details.runtime.shellMatchesHint("BitwardenDetails.copy", event.key, modifier) || details.runtime.shellMatchesHint("BitwardenDetails.copyAlternate", event.key, modifier) || details.runtime.shellMatchesHint("BitwardenDetails.reveal", event.key, modifier) || details.runtime.shellMatchesHint("BitwardenDetails.open", event.key, modifier))) {
            event.accepted = true;
            return;
        }
        const count = details.record ? details.record.fields.length : 0;
        if (event.key === details.runtime.shellKeyCode("palette", "Escape")) {
            backRequested();
        } else if (details.runtime.shellNavigates("palette", "down", event.key, "all", modifier) || details.runtime.shellNavigates("palette", "up", event.key, "all", modifier)) {
            const direction = details.runtime.shellNavigates("palette", "down", event.key, "all", modifier) ? 1 : -1;
            if (count > 1) {
                selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + direction));
                revealedIndex = -1;
                const row = fieldRepeater.itemAt(selectedIndex);
                if (row)
                    scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, row.y));
            } else {
                scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, scroll.contentY + direction));
            }
        } else if (event.key === details.runtime.shellKeyCode("palette", "PageDown") || event.key === details.runtime.shellKeyCode("palette", "PageUp") || event.key === details.runtime.shellKeyCode("palette", "D") || event.key === details.runtime.shellKeyCode("palette", "U")) {
            const down = event.key === details.runtime.shellKeyCode("palette", "PageDown") || event.key === details.runtime.shellKeyCode("palette", "D");
            scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height, scroll.contentY + (down ? scroll.height : -scroll.height)));
        } else if (count > 0 && (details.runtime.shellMatchesHint("BitwardenDetails.copy", event.key, modifier) || details.runtime.shellMatchesHint("BitwardenDetails.copyAlternate", event.key, modifier))) {
            details.panel.copyField(details.panel.detailEntry, details.record.fields[selectedIndex].key, true);
        } else if (count > 0 && details.runtime.shellMatchesHint("BitwardenDetails.reveal", event.key, modifier)) {
            if (details.record.fields[selectedIndex].concealed)
                revealedIndex = revealedIndex === selectedIndex ? -1 : selectedIndex;
        } else if (count > 0 && details.runtime.shellMatchesHint("BitwardenDetails.open", event.key, modifier)) {
            const field = details.record.fields[selectedIndex];
            if (field.openable)
                details.panel.openWebsite(details.panel.detailEntry, true, Number(field.key.slice(4)));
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
                Column {
                    width: parent.width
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
                        text: details.record ? (details.record.favorite ? "★ " : "") + details.record.kind + (details.record.folder ? " · " + details.record.folder : "") : ""
                        font.family: details.runtime.fontMono
                        font.pixelSize: details.theme.fontSize(12)
                        color: details.theme.textMuted
                    }
                }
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
                                width: Math.max(1, parent.width - copyAction.width - revealAction.width - openAction.width - parent.spacing * 3)
                                color: details.theme.textMuted
                                font.family: details.runtime.fontSans
                                font.pixelSize: details.theme.fontSize(13)
                                elide: Text.ElideRight
                            }
                            ShellAction {
                                id: revealAction
                                visible: !!fieldCard.modelData.concealed
                                width: visible ? 114 : 0
                                height: 44
                                compact: true
                                runtime: details.runtime
                                theme: details.theme
                                motion: details.motion
                                title: fieldCard.revealed ? "Hide" : "Reveal"
                                icon: fieldCard.revealed ? "󰈈" : "󰈉"
                                actionId: fieldCard.index === details.selectedIndex ? "BitwardenDetails.reveal" : ""
                                onActivated: details.revealedIndex = fieldCard.revealed ? -1 : fieldCard.index
                            }
                            ShellAction {
                                id: openAction
                                visible: !!fieldCard.modelData.openable
                                width: visible ? 114 : 0
                                height: 44
                                compact: true
                                runtime: details.runtime
                                theme: details.theme
                                motion: details.motion
                                title: "Open"
                                icon: "󰖟"
                                actionId: fieldCard.index === details.selectedIndex ? "BitwardenDetails.open" : ""
                                onActivated: details.panel.openWebsite(details.panel.detailEntry, true, Number(fieldCard.modelData.key.slice(4)))
                            }
                            ShellAction {
                                id: copyAction
                                width: 114
                                height: 44
                                compact: true
                                runtime: details.runtime
                                theme: details.theme
                                motion: details.motion
                                title: "Copy"
                                icon: "󰆏"
                                actionId: fieldCard.index === details.selectedIndex ? "BitwardenDetails.copy" : ""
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

            Column {
                width: parent.width
                spacing: details.theme.spacing2
                visible: !!details.record && details.record.attachments && details.record.attachments.length > 0

                Text {
                    width: parent.width
                    text: "Attachments · Open in Bitwarden to download"
                    font.family: details.runtime.fontSans
                    font.pixelSize: details.theme.fontSize(13)
                    color: details.theme.textMuted
                }
                Repeater {
                    model: details.record && details.record.attachments ? details.record.attachments : []
                    delegate: Text {
                        required property var modelData
                        width: body.width
                        text: modelData.name
                        elide: Text.ElideMiddle
                        font.family: details.runtime.fontMono
                        font.pixelSize: details.theme.fontSize(13)
                        color: details.theme.textStrong
                    }
                }
            }
        }
    }
}
