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
