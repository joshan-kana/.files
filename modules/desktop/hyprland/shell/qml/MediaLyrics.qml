pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import "Lyrics.js" as Lyrics

Item {
    id: root

    required property LyricsState lyrics
    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    property bool active: false
    property bool wallpaper: false
    readonly property int currentLine: lyrics.currentIndex
    readonly property int lineHeight: Math.max(theme.fontSize(70), theme.fontSize(wallpaper ? 29 : 18) * 3)
    readonly property int lyricFont: theme.fontSize(wallpaper ? 29 : 18)
    readonly property color lyricAccent: theme.roleColor("media")
    property int previousLine: -1

    function centerCurrentLine(): void {
        if (!active || !lyrics.hasLyrics || currentLine < 0)
            return;
        Qt.callLater(() => {
            if (root.active && root.lyrics.hasLyrics && root.currentLine >= 0)
                lyricList.positionViewAtIndex(root.currentLine, ListView.Center);
        });
    }

    onActiveChanged: if (active)
        centerCurrentLine()
    onCurrentLineChanged: {
        if (!active || !lyrics.hasLyrics)
            return;
        if (previousLine < 0 || Math.abs(currentLine - previousLine) > 3)
            centerCurrentLine();
        previousLine = currentLine;
    }

    ListView {
        id: lyricList
        anchors.fill: parent
        visible: root.active && root.lyrics.hasLyrics
        clip: true
        interactive: root.lyrics.quality === "plain" && !root.wallpaper
        focus: false
        reuseItems: true
        model: root.active && root.lyrics.hasLyrics ? root.lyrics.lines : []
        currentIndex: root.currentLine
        spacing: root.theme.spacing2
        highlightRangeMode: ListView.StrictlyEnforceRange
        preferredHighlightBegin: Math.max(0, (height - root.lineHeight) / 2)
        preferredHighlightEnd: preferredHighlightBegin + root.lineHeight
        highlightMoveVelocity: -1
        highlightMoveDuration: root.motion.spatialSlow

        delegate: Item {
            id: lineRow
            required property int index
            required property var modelData
            readonly property bool current: index === root.currentLine
            readonly property var segments: root.lyrics.quality === "word" && modelData.words && modelData.words.length > 0 ? modelData.words : [
                {
                    text: modelData.text,
                    from: modelData.at,
                    to: modelData.end
                }
            ]
            width: lyricList.width
            height: root.lineHeight
            // The viewport clips distant verses. Hiding delegates by index
            // would also break ListView's virtualization and leave it empty.
            opacity: root.lyrics.quality === "plain" ? 0.82 : current ? 1 : Math.abs(index - root.currentLine) === 1 ? 0.5 : 0.25
            scale: root.lyrics.quality === "plain" || current ? 1 : 0.86

            Behavior on opacity {
                NumberAnimation {
                    duration: root.motion.contentFade
                    easing.type: root.motion.enterType
                    easing.bezierCurve: root.motion.enterCurve
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: root.motion.spatialNormal
                    easing.type: root.motion.spatialType
                    easing.bezierCurve: root.motion.spatialCurve
                }
            }

            Row {
                id: textRow
                anchors.centerIn: parent
                spacing: 0
                // One shadow per visible lyric row, shared by Now Playing and
                // the wallpaper. Never allocate a separate blur for each word.
                layer.enabled: root.active && lineRow.visible
                layer.smooth: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    blurMax: 24
                    shadowBlur: 0.85
                    shadowOpacity: 0.46
                    shadowColor: root.theme.scrimBase
                    shadowVerticalOffset: root.theme.spacing1 / 2
                    autoPaddingEnabled: true
                }
                // Long verses retain all words. Scale only the lyric row if it
                // exceeds the available width; never clip or elide a lyric.
                scale: Math.min(1, (lineRow.width - root.theme.spacing4) / Math.max(1, implicitWidth))
                transformOrigin: Item.Center

                Repeater {
                    model: lineRow.segments
                    delegate: Item {
                        id: word
                        required property var modelData
                        readonly property real fill: root.lyrics.quality === "word" ? Lyrics.progress(modelData.from, modelData.to, root.lyrics.position) : root.lyrics.quality === "line" && lineRow.current ? 1 : 0
                        readonly property bool singing: root.lyrics.quality === "word" && root.lyrics.playing && lineRow.current && fill > 0 && fill < 1
                        implicitWidth: baseText.implicitWidth
                        implicitHeight: baseText.implicitHeight
                        width: implicitWidth
                        height: implicitHeight
                        transform: Translate {
                            y: word.singing && root.motion.enabled ? -Math.sin(word.fill * Math.PI) * root.theme.fontSize(2) : 0
                        }

                        Text {
                            id: baseText
                            text: String(word.modelData.text || "")
                            textFormat: Text.PlainText
                            color: root.theme.textStrong
                            font.family: root.runtime.fontSans
                            font.pixelSize: root.lyricFont
                            font.weight: lineRow.current ? Font.DemiBold : Font.Normal
                            wrapMode: Text.NoWrap
                        }
                        Item {
                            width: baseText.implicitWidth * word.fill
                            height: baseText.implicitHeight
                            clip: true
                            Text {
                                text: baseText.text
                                textFormat: Text.PlainText
                                color: root.lyricAccent
                                font: baseText.font
                                wrapMode: Text.NoWrap
                            }
                        }
                    }
                }
            }
        }
    }

    Text {
        anchors.centerIn: parent
        width: parent.width - root.theme.spacing4 * 2
        visible: root.active && !root.wallpaper && !root.lyrics.hasLyrics
        text: root.lyrics.status === "loading" ? "Finding synchronized lyrics…" : root.lyrics.status === "error" ? "Lyrics lookup failed" : root.lyrics.status === "unavailable" ? "No matching lyrics found" : "Play music to see synchronized lyrics"
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: root.theme.textMuted
        font.family: root.runtime.fontSans
        font.pixelSize: root.theme.fontSupporting
    }
}
