pragma ComponentBehavior: Bound
import QtQuick
import "KeyboardShortcutMap.js" as ShortcutMap

Item {
    id: board

    required property RuntimeConfig runtime
    required property Theme theme
    required property Motion motion
    required property var profile
    property int layerIndex: 0
    property var matches: ({})
    property string selectedKey: ""
    property string hoveredKey: ""
    property real zoomFactor: 1
    property real viewportWidth: width
    property real viewportHeight: height

    signal keySelected(string id)
    signal keyHovered(string id, bool hovered, real sceneX, real sceneY)
    signal keyTriggered(string id)

    readonly property var keys: profile?.keys || []
    readonly property var bounds: measure(keys)
    readonly property real fitScale: Math.max(0.1, Math.min((viewportWidth - 12) / Math.max(1, bounds.w), (viewportHeight - 12) / Math.max(1, bounds.h)))
    readonly property real keyScale: fitScale * zoomFactor
    readonly property real offsetX: (width - bounds.w * keyScale) / 2
    readonly property real offsetY: (height - bounds.h * keyScale) / 2

    function measure(layout: var): var {
        if (!layout.length)
            return {
                x: 0,
                y: 0,
                w: 1,
                h: 1
            };
        let minX = Infinity;
        let minY = Infinity;
        let maxX = -Infinity;
        let maxY = -Infinity;
        for (const key of layout) {
            const angle = (key.angle || 0) * Math.PI / 180;
            const halfW = (Math.abs(Math.cos(angle)) * key.w + Math.abs(Math.sin(angle)) * key.h) / 2;
            const halfH = (Math.abs(Math.sin(angle)) * key.w + Math.abs(Math.cos(angle)) * key.h) / 2;
            const cx = key.x + key.w / 2;
            const cy = key.y + key.h / 2;
            minX = Math.min(minX, cx - halfW);
            minY = Math.min(minY, cy - halfH);
            maxX = Math.max(maxX, cx + halfW);
            maxY = Math.max(maxY, cy + halfH);
        }
        return {
            x: minX,
            y: minY,
            w: maxX - minX,
            h: maxY - minY
        };
    }

    function triggerKey(id) {
        keyTriggered(id);
    }

    Repeater {
        id: keyRepeater
        model: board.keys

        delegate: Item {
            id: keycap
            required property var modelData
            property StateLayer activeEffect: null
            Connections {
                target: board
                function onKeyTriggered(id) {
                    if (id === keycap.modelData.id)
                        keycap.trigger();
                }
            }

            readonly property bool highlighted: (board.matches[modelData.id] || []).length > 0
            readonly property bool inspected: (board.hoveredKey || board.selectedKey) === modelData.id
            readonly property var assignment: ShortcutMap.effectiveKey(board.profile, board.layerIndex, modelData.id)
            readonly property real visualInset: Math.min(1.5, Math.min(width, height) * 0.045)
            readonly property string legend: board.profile.layers?.[assignment.layer]?.labels?.[modelData.id] || ShortcutMap.tapDescription(assignment.tap) || ShortcutMap.legend(assignment.code) || ShortcutMap.holdDescription(assignment.hold) || modelData.label || ""

            function trigger() {
                if (activeEffect) {
                    activeEffect.trigger();
                } else {
                    board.keySelected(modelData.id);
                    activeEffect?.playPressFeedback(width / 2, height / 2);
                }
            }

            x: board.offsetX + (modelData.x - board.bounds.x) * board.keyScale
            y: board.offsetY + (modelData.y - board.bounds.y) * board.keyScale
            width: modelData.w * board.keyScale
            height: modelData.h * board.keyScale
            rotation: modelData.angle || 0
            Accessible.role: Accessible.Button
            Accessible.name: legend || modelData.id
            Accessible.description: highlighted ? "Has desktop shortcuts" : "No matching desktop shortcuts"
            Accessible.onPressAction: keycap.trigger()

            Rectangle {
                id: keyBody
                anchors.fill: parent
                anchors.margins: keycap.visualInset
                radius: Math.min(width, height) * 0.17
                scale: keycap.activeEffect?.defaultEffectScale || 1
                color: keycap.highlighted ? board.theme.choiceFill(board.theme.choiceColor) : board.theme.controlBase
                border.color: keycap.inspected ? board.theme.focusColor : keycap.highlighted ? board.theme.readableRoleColor("choice") : board.theme.outline
                border.width: keycap.inspected ? 2 : 1
                Behavior on color {
                    ColorAnimation {
                        duration: board.motion.effectsFast
                        easing.type: board.motion.effectsType
                        easing.bezierCurve: board.motion.effectsCurve
                    }
                }
                Behavior on border.color {
                    ColorAnimation {
                        duration: board.motion.effectsFast
                        easing.type: board.motion.effectsType
                        easing.bezierCurve: board.motion.effectsCurve
                    }
                }

                Text {
                    anchors.centerIn: parent
                    width: parent.width - 4
                    text: keycap.legend
                    color: keycap.highlighted ? board.theme.textStrong : board.theme.textMuted
                    font.family: board.runtime.fontMono
                    font.pixelSize: Math.max(7, Math.min(board.theme.fontSize(13), keycap.height * 0.38))
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    visible: keycap.width >= 13 && keycap.height >= 12 && (keycap.legend.length <= 3 || keycap.width >= 32)
                }
            }

            HoverHandler {
                id: keyHover
                property point lastPosition: Qt.point(-1, -1)
                onHoveredChanged: {
                    lastPosition = point.scenePosition;
                    board.keyHovered(keycap.modelData.id, hovered, point.scenePosition.x, point.scenePosition.y);
                }
                onPointChanged: {
                    if (!hovered || point.scenePosition.x === lastPosition.x && point.scenePosition.y === lastPosition.y)
                        return;
                    lastPosition = point.scenePosition;
                    board.keyHovered(keycap.modelData.id, true, point.scenePosition.x, point.scenePosition.y);
                }
            }

            MouseArea {
                anchors.fill: parent
                onPressed: keycap.trigger()
            }

            // One rich interaction is enough for the selected/hovered key.
            // Instantiating ripples and Shapes for the entire physical board
            // costs substantial memory even when every other key is idle.
            Loader {
                id: effects
                anchors.fill: parent
                anchors.margins: keycap.visualInset
                active: keycap.inspected
                sourceComponent: Component {
                    StateLayer {
                        Component.onCompleted: keycap.activeEffect = this
                        Component.onDestruction: {
                            if (keycap.activeEffect === this)
                                keycap.activeEffect = null;
                        }
                        theme: board.theme
                        motion: board.motion
                        cornerRadius: keyBody.radius
                        stateColor: board.theme.focusColor
                        selected: keycap.inspected
                        onActivated: board.keySelected(keycap.modelData.id)
                    }
                }
            }
        }
    }
}
