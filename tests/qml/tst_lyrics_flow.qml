pragma ComponentBehavior: Bound
import QtQuick
import QtTest
import "../../modules/desktop/hyprland/shell/qml/Lyrics.js" as Lyrics

// A QML layout contract: timed-word segments remain legible when their
// containing surface shrinks. The lyric renderer consumes the same primitives.
TestCase {
    id: suite
    name: "LyricsFlow"
    when: windowShown

    Item {
        id: viewport
        width: 220
        height: 500

        Flow {
            id: lyricFlow
            width: viewport.width
            spacing: 0
            Repeater {
                model: ["Multilingual ", "lyrics ", "should ", "wrap ", "naturally ", "without ", "shrinking "]
                delegate: Item {
                    id: word
                    required property string modelData
                    implicitWidth: segment.implicitWidth
                    implicitHeight: segment.implicitHeight
                    width: Math.min(implicitWidth, lyricFlow.width)
                    height: segment.height
                    Text {
                        id: segment
                        width: parent.width
                        text: word.modelData
                        font.pixelSize: 23
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }
        }
    }

    readonly property var timedRows: [
        {
            text: "An actual sung phrase",
            words: [
                {
                    text: "An ",
                    from: 1,
                    to: 2
                },
                {
                    text: "actual ",
                    from: 2,
                    to: 3
                },
                {
                    text: "sung phrase",
                    from: 3,
                    to: 4
                }
            ],
            backgrounds: [
                {
                    text: "Harmony",
                    at: 2,
                    end: 4
                }
            ]
        }
    ]

    ListView {
        id: timedLines
        width: 300
        height: 100
        model: suite.timedRows
        delegate: Item {
            required property var modelData
            readonly property bool timedWords: Lyrics.hasEntries(modelData.words)
            readonly property bool backingVoice: Lyrics.hasEntries(modelData.backgrounds)
            readonly property int segments: timedWords ? modelData.words.length : 1
            objectName: [timedWords, backingVoice, segments].join(":")
            width: timedLines.width
            height: 36
        }
    }

    function test_qmlSequenceModelsKeepWordAndBackgroundTimings() {
        tryCompare(timedLines, "count", 1);
        const line = timedLines.itemAtIndex(0);
        verify(line !== null);
        compare(line.objectName, "true:true:3");
        verify(!Lyrics.hasEntries(null));
        verify(!Lyrics.hasEntries([]));
    }

    function test_lyricsColourAndWordMovementContracts() {
        const modes = ["neutral", "theme", "custom"];
        verify(Lyrics.validHighlightColor({
            mode: "custom",
            custom: "#7EDAC1"
        }, modes));
        verify(Lyrics.validHighlightColor({
            mode: "neutral",
            custom: "#123456"
        }, modes));
        verify(!Lyrics.validHighlightColor({
            mode: "custom",
            custom: "#12345"
        }, modes));
        compare(Lyrics.wordLift(0.5, 0, true), 0);
        compare(Lyrics.wordLift(0.5, 4, true), -4);
        compare(Lyrics.wordLift(0.5, 4, false), 0);
    }

    function test_upcomingVerseIsVisibleBeforeItsFirstTimestamp() {
        const verses = [
            {
                at: 9,
                end: 11,
                text: "First verse"
            },
            {
                at: 13,
                end: 15,
                text: "Second verse"
            }
        ];
        const before = Lyrics.currentIndex(verses, 0);
        compare(before, -1);
        verify(Lyrics.lyricOpacity(0, before, 2, false) > 0);
        verify(Lyrics.lyricOpacity(1, before, 2, false) > 0);
        compare(Lyrics.lyricOpacity(3, before, 2, false), 0);
        compare(Lyrics.lyricFill("line", verses[0].at, verses[0].end, 0, false), 0);
        compare(Lyrics.currentIndex(verses, 9), 0);
        compare(Lyrics.lyricOpacity(0, 0, 2, false), 1);
    }

    function test_activeVerseSurvivesGapAfterWordEnds() {
        const rows = [
            {
                at: 10,
                end: 11.5,
                text: "First line"
            },
            {
                at: 13.3,
                end: 15,
                text: "Second line"
            }
        ];
        const inGap = Lyrics.currentIndex(rows, 12);
        compare(inGap, 0);
        verify(Lyrics.isCurrentLine(0, inGap, rows[0].text));
        compare(Lyrics.lyricOpacity(0, inGap, 0, false), 1);
        compare(Lyrics.progress(rows[0].at, rows[0].end, 12), 1);
        const next = Lyrics.currentIndex(rows, rows[1].at);
        compare(next, 1);
        verify(Lyrics.isCurrentLine(1, next, rows[1].text));
        verify(!Lyrics.isCurrentLine(0, next, rows[0].text));
    }

    function test_qmlJavaScriptSupportsRecordingSelection() {
        const recording = Lyrics.recordingKey("Example", "Test artist", "", 22);
        verify(recording.length > 0);
        const records = {};
        records[recording] = 7654321;
        compare(Lyrics.selectedRecord(records, recording), 7654321);
        compare(Lyrics.selectedRecord(records, "missing"), 0);
        compare(Lyrics.highlightMode("word", "word", false), "line");
        compare(Lyrics.progress(1, 3, 2), 0.5);
    }

    function test_variableHeightWithWrappedWords() {
        try {
            viewport.width = 220;
            wait(25);
            const narrow = lyricFlow.implicitHeight;
            verify(narrow > 0);
            verify(narrow > lyricFlow.children[0].height);
            viewport.width = 900;
            wait(25);
            verify(lyricFlow.implicitHeight < narrow);
            verify(lyricFlow.children.filter(child => child.modelData !== undefined).every(child => child.width <= lyricFlow.width));
        } finally {
            viewport.width = 220;
        }
    }

    function test_extremeNarrowWidthRemainsNonzero() {
        try {
            viewport.width = 15;
            wait(25);
            verify(lyricFlow.implicitHeight > 0);
            verify(lyricFlow.children.filter(child => child.modelData !== undefined).every(child => child.width > 0 && child.width <= lyricFlow.width));
        } finally {
            viewport.width = 220;
        }
    }
}
