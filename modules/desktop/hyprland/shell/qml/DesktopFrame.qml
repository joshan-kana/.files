pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "FrameGeometry.js" as FrameGeometry

// A single geometric silhouette per screen: the desktop frame, bar islands,
// expanded hub and notification dock share one continuous inside boundary.
// Exclusion zones are separate one-pixel surfaces with no input area; the
// compositor remains the sole owner of dynamic window gaps.
Variants {
    id: frame

    required property Theme theme
    required property Motion motion
    required property SystemState system
    property bool enabled: true
    property bool barVisible: true
    // Only blur the shared frame while at least one screen exposes it.
    // Fullscreen clients hide the frame without destroying its Wayland layer.
    readonly property bool glassExposed: enabled && Quickshell.screens.some(screen => {
        const monitor = Hyprland.monitorFor(screen);
        return !(monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false);
    })
    property var islands: ({})
    property var hub: null
    property var hubScreen: null
    property var toastByOutput: ({})
    property var osd: null
    property var osdScreen: null
    property var resize: null
    property var resizeScreen: null
    property var inspection: null
    property var inspectionScreen: null
    property color busyColor: theme.progressColor
    property bool busy: false
    property var busyScreen: null
    readonly property real thickness: theme.frameThickness
    readonly property real rounding: theme.frameRounding
    // Keep the one-pixel frame outline readable against wallpaper glass.
    // Audio colours belong in the continuous surface fill, not the stroke.
    readonly property color reactiveBorder: Qt.rgba(theme.subtleBorder.r, theme.subtleBorder.g, theme.subtleBorder.b, theme.shellGlassEnabled ? theme.glassContourBorder.a : theme.subtleBorder.a)
    model: Quickshell.screens

    delegate: Scope {
        id: output
        required property var modelData
        readonly property var monitor: Hyprland.monitorFor(modelData)
        readonly property bool fullscreen: monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false
        readonly property bool exposed: frame.enabled && !fullscreen

        // The first spectrum-shell gradient concentrated its transition
        // around the centre hub instead of assigning every FFT band a stop.
        readonly property real gradientInset: Math.max(0.005, Math.min(0.45, (modelData.width - frame.theme.controlsDetailWidth) / (2 * Math.max(1, modelData.width))))
        readonly property bool busyHere: frame.busy && (!frame.busyScreen || frame.busyScreen === modelData)
        SquircleGeometry {
            id: squircleGeometry
        }
        // Collect reactive sources cheaply, then build the expensive shared
        // outline once after all same-turn geometry changes have settled.
        readonly property var geometryInputs: [modelData ? modelData.width : 1, modelData ? modelData.height : 1, frame.thickness, frame.rounding, frame.theme.squircleExponent, frame.barVisible ? (frame.islands[modelData.name] || []) : [], frame.hubScreen === modelData ? frame.hub : null, (frame.toastByOutput[modelData.name] || []), squircleGeometry, frame.osdScreen === modelData ? frame.osd : null, frame.resizeScreen === modelData ? frame.resize : null, frame.inspectionScreen === modelData ? frame.inspection : null]
        property var geometry: ({
                inner: "",
                fill: "",
                hoverFill: "",
                pressedFill: "",
                length: 0,
                points: []
            })
        property var renderedHub: null
        property bool refreshingContour: false

        function invalidateContour(): void {
            refreshingContour = true;
            refreshingContour = false;
        }

        function hubGeometryChanged(): bool {
            const hub = geometryInputs[6];
            if (!hub || !hub.visible)
                return renderedHub !== null;
            return !renderedHub || renderedHub[0] !== hub.x || renderedHub[1] !== hub.y || renderedHub[2] !== hub.width || renderedHub[3] !== hub.height;
        }

        function rebuildGeometry(): void {
            const args = geometryInputs;
            output.geometry = FrameGeometry.contour(args[0], args[1], args[2], args[3], args[4], args[5], args[6], args[7], args[8], null, [args[9], args[10], args[11]], false);
            const hub = args[6];
            const refreshContour = renderedHub && (!hub || !hub.visible || Math.abs(hub.height - renderedHub[3]) > 0.1 || Math.abs(hub.width - renderedHub[2]) > 0.1);
            renderedHub = hub && hub.visible ? [hub.x, hub.y, hub.width, hub.height] : null;
            // Qt can retain an outdated full-screen Shape while a connected
            // hub resizes. Invalidate it after the new contour is committed,
            // not while its path binding is still being updated. The toggle
            // completes before another frame is painted.
            if (refreshContour)
                Qt.callLater(output.invalidateContour);
        }

        onGeometryInputsChanged: {
            // The hub owns the visible continuous outline during its morph.
            // Deferred rebuilding left that edge a frame behind the panel.
            // Keep coalescing unrelated frame inputs to avoid redundant paths.
            if (output.hubGeometryChanged())
                output.rebuildGeometry();
            else
                Qt.callLater(output.rebuildGeometry);
        }
        Component.onCompleted: output.rebuildGeometry()

        PanelWindow {
            id: drawing
            screen: output.modelData
            // Keep the compositor's backing surface stable across toggles.
            // Recreating an entire screen layer causes black texture remnants.
            visible: true
            color: "transparent"
            focusable: false
            exclusionMode: ExclusionMode.Ignore
            implicitWidth: screen ? screen.width : 1
            implicitHeight: screen ? screen.height : 1
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }
            WlrLayershell.namespace: "desktop-shell-frame"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            // The frame's stable, mapped surface owns session idle inhibition.
            // Bar visibility and desktop frame presentation never cancel it.
            IdleInhibitor {
                window: drawing
                enabled: frame.system.idleInhibited
            }
            mask: Region {
                item: Item {
                    width: 0
                    height: 0
                }
            }

            Shape {
                // Keep the backing layer and drawn contour alive while the
                // frame fades. Toggling Shape.visible discarded its geometry
                // instantly and made bar islands jump between visual modes.
                // After the fade finishes, remove the hidden Shape from the
                // scene graph without ever recreating the Wayland surface.
                visible: opacity > 0 && !output.refreshingContour
                opacity: output.exposed ? 1 : 0
                Behavior on opacity {
                    NumberAnimation {
                        duration: frame.motion.morph
                        easing.type: frame.motion.morphType
                        easing.bezierCurve: frame.motion.morphCurve
                    }
                }
                anchors.fill: parent
                antialiasing: true
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    fillRule: Qt.OddEvenFill
                    // Keep content opaque, but let the compositor sample the
                    // wallpaper through the shared frame's actual silhouette.
                    strokeWidth: -1
                    fillGradient: LinearGradient {
                        x1: 0
                        y1: 0
                        x2: drawing.width
                        y2: 0
                        GradientStop {
                            position: 0
                            color: frame.theme.reactiveFrameColor(0)
                        }
                        GradientStop {
                            position: output.gradientInset
                            color: frame.theme.reactiveFrameColor(0)
                        }
                        GradientStop {
                            position: 0.5
                            color: frame.theme.reactiveFrameColor(0.5)
                        }
                        GradientStop {
                            position: 1 - output.gradientInset
                            color: frame.theme.reactiveFrameColor(1)
                        }
                        GradientStop {
                            position: 1
                            color: frame.theme.reactiveFrameColor(1)
                        }
                    }
                    PathSvg {
                        path: output.geometry.fill || "M 0 0 L 0.01 0 L 0 0.01 Z"
                    }
                }
                ShapePath {
                    fillColor: Qt.rgba(frame.theme.textStrong.r, frame.theme.textStrong.g, frame.theme.textStrong.b, 0.075)
                    strokeWidth: -1
                    PathSvg {
                        path: output.geometry.hoverFill || "M 0 0 L 0.01 0 L 0 0.01 Z"
                    }
                }
                ShapePath {
                    fillColor: Qt.rgba(frame.theme.textStrong.r, frame.theme.textStrong.g, frame.theme.textStrong.b, 0.16)
                    strokeWidth: -1
                    PathSvg {
                        path: output.geometry.pressedFill || "M 0 0 L 0.01 0 L 0 0.01 Z"
                    }
                }
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: frame.reactiveBorder
                    strokeWidth: frame.theme.borderThin
                    joinStyle: ShapePath.RoundJoin
                    PathSvg {
                        path: output.geometry.inner || "M 0 0 L 0.01 0 L 0 0.01 Z"
                    }
                }
            }

            BusyContour {
                anchors.fill: parent
                motion: frame.motion
                active: output.exposed && output.busyHere
                contourPath: output.geometry.inner
                highlightColor: frame.busyColor
            }
        }

        Reservation {
            active: output.exposed
            inset: frame.thickness
            anchors.left: true
        }
        Reservation {
            active: output.exposed
            inset: frame.thickness
            anchors.right: true
        }
        Reservation {
            active: output.exposed
            inset: frame.thickness
            anchors.bottom: true
        }
        Reservation {
            active: output.exposed && !frame.barVisible
            inset: frame.thickness
            anchors.top: true
        }
    }

    // Invisible, 1px layers reserve the frame inset. The bar already
    // reserves its full top height, so never stack a second top zone.
    component Reservation: PanelWindow {
        property bool active: false
        property real inset: 0
        visible: active
        screen: output.modelData
        color: "transparent"
        focusable: false
        implicitWidth: 1
        implicitHeight: 1
        exclusiveZone: active ? inset : 0
        WlrLayershell.namespace: "desktop-shell-frame-reservation"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {
            item: Item {
                width: 0
                height: 0
            }
        }
    }
}
