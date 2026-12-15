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
    readonly property bool untimed: lyrics.quality === "plain" || !lyrics.canSync
    readonly property int lyricFont: Math.round(theme.fontSize(wallpaper ? 29 : 18) * lyrics.appearance.lyricsFontScale)
    readonly property int lineHeight: Math.max(theme.fontSize(40), Math.ceil(lyricFont * lyrics.appearance.lyricsLineSpacing))
    readonly property int contextLines: lyrics.appearance.lyricsContextLines
    readonly property string highlightPreference: lyrics.appearance.lyricsHighlightMode
    readonly property bool showTranslation: lyrics.appearance.lyricsShowTranslation
    readonly property bool showRomanization: lyrics.appearance.lyricsShowRomanization
    readonly property bool showBackgroundVocals: lyrics.appearance.lyricsShowBackgroundVocals
    readonly property bool duetLayout: lyrics.appearance.lyricsDuetLayout
    readonly property int textAlignment: lyrics.appearance.lyricsAlignment === "left" ? Text.AlignLeft : lyrics.appearance.lyricsAlignment === "right" ? Text.AlignRight : Text.AlignHCenter
    readonly property var highlightColor: lyrics.appearance.lyricsHighlightColor
    readonly property color lyricAccent: highlightColor.mode === "neutral" ? theme.textBright : theme.contrastColor(highlightColor.mode === "custom" ? Qt.color(highlightColor.custom) : theme.accent, theme.panelBase, 4.5)
    readonly property color lyricBase: theme.text
    property int previousLine: -1

    function centerCurrentLine(): void {
        if (!active || !lyrics.hasLyrics || lyrics.lines.length === 0)
            return;
        Qt.callLater(() => {
            if (root.active && root.lyrics.hasLyrics)
                lyricList.positionViewAtIndex(Math.max(0, root.currentLine), ListView.Center);
        });
    }

    onActiveChanged: if (active)
        centerCurrentLine()
    Connections {
        target: root.lyrics
        function onLinesChanged(): void {
            root.previousLine = -1;
            root.centerCurrentLine();
        }
    }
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
        interactive: root.untimed && !root.wallpaper
        focus: false
        reuseItems: true
        model: root.active && root.lyrics.hasLyrics ? root.lyrics.displayLines : []
        currentIndex: root.untimed || !root.active || !root.lyrics.hasLyrics ? -1 : Math.max(0, root.currentLine)
        spacing: root.theme.spacing1
        highlightRangeMode: root.untimed ? ListView.NoHighlightRange : ListView.StrictlyEnforceRange
        preferredHighlightBegin: Math.max(0, (height - root.lineHeight) / 2)
        preferredHighlightEnd: preferredHighlightBegin + root.lineHeight
        highlightMoveVelocity: -1
        highlightMoveDuration: root.motion.spatialSlow

        delegate: Item {
            id: lineRow
            required property int index
            required property var modelData
            // Individual word timestamps control fill. The visible line stays
            // selected during a pause until the next sung phrase starts.
            readonly property bool current: Lyrics.isCurrentLine(index, root.currentLine, modelData.text)
            readonly property bool hasWords: root.lyrics.quality === "word" && Lyrics.hasEntries(modelData.words)
            readonly property string highlight: Lyrics.highlightMode(root.untimed ? "plain" : root.lyrics.quality, root.highlightPreference, hasWords)
            readonly property string supporting: [root.showTranslation && modelData.translation ? String(modelData.translation) : "", root.showRomanization && modelData.romanization ? String(modelData.romanization) : ""].filter(Boolean).join("\n")
            readonly property var backgrounds: root.showBackgroundVocals && Lyrics.hasEntries(modelData.backgrounds) ? modelData.backgrounds : []
            readonly property string backgroundLyrics: backgrounds.map(voice => voice.text).join("  ")
            readonly property bool backgroundActive: backgrounds.some(voice => root.lyrics.position >= voice.at && root.lyrics.position < voice.end)
            readonly property bool duet: root.duetLayout && modelData.duet === true
            readonly property real nextLineAt: root.lyrics.displayLines[index + 1]?.at ?? NaN
            readonly property var segments: hasWords && highlight === "word" ? modelData.words : [
                {
                    text: modelData.text,
                    from: modelData.at,
                    to: modelData.end
                }
            ]
            width: lyricList.width
            height: Math.max(root.lineHeight, textRow.implicitHeight + (backgroundText.visible ? backgroundText.implicitHeight + root.theme.spacing1 : 0) + (supportingText.visible ? supportingText.implicitHeight + root.theme.spacing1 : 0) + root.theme.spacing2 * 2)
            opacity: Lyrics.lyricOpacity(index, root.currentLine, root.contextLines, root.untimed)
            scale: root.untimed || current ? 1 : 0.96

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

            TextMetrics {
                id: lineMeasure
                text: String(lineRow.modelData.text || "")
                font.family: root.runtime.fontSans
                font.pixelSize: root.lyricFont
                font.weight: Font.DemiBold
            }

            Flow {
                id: textRow
                x: lineRow.duet ? lineRow.modelData.speakerIndex % 2 === 0 ? root.theme.spacing4 : lineRow.width - width - root.theme.spacing4 : root.textAlignment === Text.AlignLeft ? root.theme.spacing4 : root.textAlignment === Text.AlignRight ? lineRow.width - width - root.theme.spacing4 : (lineRow.width - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -((backgroundText.visible ? backgroundText.implicitHeight + root.theme.spacing1 : 0) + (supportingText.visible ? supportingText.implicitHeight + root.theme.spacing1 : 0)) / 2
                width: Math.max(1, Math.min(lineRow.width * (lineRow.duet ? 0.78 : 1) - root.theme.spacing4 * 2, lineMeasure.advanceWidth))
                spacing: 0
                layoutDirection: lineRow.modelData.direction === "rtl" ? Qt.RightToLeft : Qt.LeftToRight
                // One shadow per visible lyric row, shared by Now Playing and
                // the wallpaper. Never allocate a separate blur for each word.
                layer.enabled: root.active && lineRow.visible && lineRow.opacity > 0 && root.lyrics.appearance.lyricsShadowOpacity > 0
                layer.smooth: true
                layer.effect: MultiEffect {
                    shadowEnabled: true
                    blurMax: 24
                    shadowBlur: root.lyrics.appearance.lyricsShadowBlur
                    shadowOpacity: root.lyrics.appearance.lyricsShadowOpacity
                    shadowColor: root.theme.scrimBase
                    shadowVerticalOffset: root.theme.spacing1 / 2
                    autoPaddingEnabled: true
                }
                Repeater {
                    model: lineRow.segments
                    delegate: Item {
                        id: word
                        required property var modelData
                        readonly property real fill: {
                            if (lineRow.highlight === "word") {
                                if (lineRow.index < root.currentLine && Number.isFinite(modelData.to) && modelData.to <= lineRow.nextLineAt)
                                    return 1;
                                if (lineRow.index > root.currentLine && Number.isFinite(modelData.from) && Number.isFinite(modelData.to) && modelData.to >= modelData.from && modelData.from >= lineRow.modelData.at)
                                    return 0;
                            }
                            return Lyrics.lyricFill(lineRow.highlight, modelData.from, modelData.to, root.lyrics.position, lineRow.current);
                        }
                        readonly property bool singing: lineRow.highlight === "word" && root.lyrics.playing && lineRow.current && fill > 0 && fill < 1
                        implicitWidth: baseText.implicitWidth
                        implicitHeight: baseText.implicitHeight
                        width: Math.min(implicitWidth, textRow.width)
                        height: baseText.height
                        transform: Translate {
                            y: Lyrics.wordLift(word.fill, root.theme.fontSize(2) * root.lyrics.appearance.lyricsWordMovement, word.singing && root.motion.enabled)
                        }

                        Text {
                            id: baseText
                            width: word.width
                            text: String(word.modelData.text || "")
                            textFormat: Text.PlainText
                            color: root.lyricBase
                            font.family: root.runtime.fontSans
                            font.pixelSize: root.lyricFont
                            font.weight: Font.DemiBold
                            wrapMode: Text.WrapAnywhere
                        }
                        Item {
                            width: Math.min(baseText.width, baseText.implicitWidth * word.fill)
                            height: baseText.height
                            clip: true
                            Text {
                                text: baseText.text
                                textFormat: Text.PlainText
                                width: baseText.width
                                color: root.lyricAccent
                                font: baseText.font
                                wrapMode: Text.WrapAnywhere
                            }
                        }
                    }
                }
            }
            Text {
                id: backgroundText
                x: textRow.x
                anchors.top: textRow.bottom
                anchors.topMargin: root.theme.spacing1
                width: textRow.width
                visible: lineRow.backgroundLyrics.length > 0
                text: lineRow.backgroundLyrics
                textFormat: Text.PlainText
                horizontalAlignment: lineRow.duet && lineRow.modelData.speakerIndex % 2 !== 0 ? Text.AlignRight : root.textAlignment
                wrapMode: Text.WordWrap
                color: root.lyricAccent
                opacity: lineRow.backgroundActive ? 1 : 0.58
                font.family: root.runtime.fontSans
                font.pixelSize: Math.round(root.lyricFont * 0.76)
                font.italic: true
                Behavior on opacity {
                    Anim {
                        motion: root.motion
                        type: Anim.DefaultEffects
                    }
                }
            }

            Text {
                id: supportingText
                x: textRow.x
                anchors.top: backgroundText.visible ? backgroundText.bottom : textRow.bottom
                anchors.topMargin: root.theme.spacing1
                width: textRow.width
                visible: lineRow.supporting.length > 0
                text: lineRow.supporting
                textFormat: Text.PlainText
                horizontalAlignment: lineRow.duet && lineRow.modelData.speakerIndex % 2 !== 0 ? Text.AlignRight : root.textAlignment
                wrapMode: Text.WordWrap
                color: root.theme.textMuted
                font.family: root.runtime.fontSans
                font.pixelSize: Math.round(root.lyricFont * 0.60)
            }

            TapHandler {
                enabled: !root.wallpaper && !root.untimed && root.lyrics.media.seekable && Number.isFinite(lineRow.modelData.at)
                onTapped: {
                    root.lyrics.media.seekTo(lineRow.modelData.at);
                    root.lyrics.syncPosition(true);
                }
            }
        }
    }

    Text {
        anchors.centerIn: parent
        width: parent.width - root.theme.spacing4 * 2
        visible: root.active && !root.wallpaper && !root.lyrics.hasLyrics
        text: root.lyrics.status === "loading" ? "Finding synchronized lyrics…" : root.lyrics.status === "error" ? "Lyrics lookup failed" : root.lyrics.status === "instrumental" ? "Instrumental recording" : root.lyrics.status === "unavailable" ? "No matching lyrics found" : "Play music to see synchronized lyrics"
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        color: root.theme.textMuted
        font.family: root.runtime.fontSans
        font.pixelSize: root.theme.fontSupporting
    }
}
