pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import DesktopShell.Visuals 1.0
import "FrameGeometry.js" as FrameGeometry

PanelWindow {
    id: host

    required property RuntimeConfig runtime
    required property AppearancePreferences appearance
    required property Theme theme
    required property Motion motion
    required property ShellExpansionState expansionState
    required property RecordingState recordingState
    property var barWindows: []

    signal recordingStopRequested

    property Component mediaComponent: null
    property Component systemComponent: null
    property Component calendarComponent: null
    property Component weatherComponent: null
    property Component activityComponent: null
    property bool contentExpanded: false
    property bool closing: false
    property bool contentRevealed: false
    // Label transitions share one easing curve with the tile layout.
    // The panel is interpolated between its measured endpoints, not driven
    // by each nested child's intermediate height.
    property bool labelMorphActive: false
    // Disable implicit height Behavior only while handing the final frame
    // back to the measured layout. It must not create a second animation.
    property bool labelMorphReleasing: false
    FrameAnimation {
        running: host.labelMorphReleasing
        property int paintedFrames: 0
        onRunningChanged: paintedFrames = 0
        onTriggered: {
            // A finished signal can precede the final QML measurement by
            // one frame. Keep Behavior disabled until both have settled.
            if (++paintedFrames >= 2)
                host.labelMorphReleasing = false;
        }
    }
    property string labelMorphView: ""
    readonly property bool labelMorphSurfaceActive: labelMorphActive && expansionState.hasCurrent && !closing && expansionState.currentName === labelMorphView
    property real labelMorphFromWidth: 0
    property real labelMorphToWidth: 0
    property real labelMorphFromHeight: 0
    property real labelMorphToHeight: 0

    // Page switches have one geometry clock. Independent width/height
    // Behaviors can begin on different frames after a Loader changes,
    // leaving the lower edge chasing the outgoing page.
    property MorphClock navigationClock: MorphClock {
        id: navigationTimeline
        duration: host.navigationMorphDuration
        curve: host.motion.morphCurve
        onFinished: {
            navigationLayoutHold.stop();
            host.motion.navigationPreparing = false;
        }
    }
    property alias navigationMorphActive: navigationTimeline.active
    property alias navigationMorphPending: navigationTimeline.pending
    property alias navigationMorphProgress: navigationTimeline.progress
    property real navigationFromWidth: 0
    property real navigationFromHeight: 0
    property real navigationToWidth: 0
    property real navigationToHeight: 0

    // A page or detail change owns one geometric phase. QML's NumberAnimation
    // can stall on a slow frame while a detail's opacity finishes separately;
    // elapsed-time progress keeps the footer and outline on the same clock.
    property real navigationMorphDuration: motion.morph
    function beginNavigationMorph(duration: real): void {
        labelMorphActive = false;
        labelMorphReleasing = false;
        navigationFromWidth = shellSurface.width;
        navigationFromHeight = shellSurface.height;
        navigationToWidth = navigationFromWidth;
        navigationToHeight = navigationFromHeight;
        navigationMorphDuration = duration;
        navigationClock.prepare();
        motion.navigationPreparing = true;
        navigationLayoutHold.restart();
    }
    function commitNavigationMorph(): void {
        navigationToWidth = targetWidth;
        navigationToHeight = targetHeight;
        navigationClock.commit();
    }
    function finishNavigationMorph(): void {
        navigationClock.finish();
    }

    // Navigation and Labels use separate geometry owners. The measured page
    // destination resumes after the active transition has settled.

    // The measured center island remains the single docking target for all
    // hub pages, regardless of the island that originally opened the page.
    property var dockOrigin: ({
            center: 0,
            width: 0,
            height: 0
        })
    property real closeWidth: 0
    property real closeHeight: 0
    property real closeStartWidth: 0
    property real closeStartHeight: 0
    property real closeLayoutWidth: 0
    property real closeLayoutHeight: 0
    // One shared visibility track for Controls and every detail gallery.
    property real chromeOpacity: expansionState.hasCurrent && contentExpanded ? 1 : 0
    Behavior on chromeOpacity {
        NumberAnimation {
            duration: host.motion.morph
            easing.type: host.motion.morphType
            easing.bezierCurve: host.motion.morphCurve
        }
    }
    property bool themeTerminalActive: false
    property bool frameEnabled: true
    property bool barVisible: true
    readonly property var frameBounds: ({
            x: (screen ? (screen.width - viewportWidth) / 2 : 0) + shellSurface.x,
            y: topOffset + shellSurface.y,
            width: shellSurface.width,
            height: shellSurface.height,
            visible: (expansionState.hasCurrent || closing) && shellSurface.opacity > 0.01
        })
    readonly property real topOffset: frameVisible ? theme.frameThickness : barVisible ? theme.barInsetTop : theme.spacing4
    readonly property bool frameVisible: frameEnabled && !(Hyprland.monitorFor(screen)?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false)
    // The clock's reveal is driven by the actual contraction, not the
    // outgoing page's implicitWidth (Activity and Now Playing differ).
    readonly property real clockReveal: {
        if (!barVisible)
            return 0;
        if (expansionState.hasCurrent)
            return 0;
        if (!closing)
            return 1;
        const widthSpan = Math.max(1, closeStartWidth - closeWidth);
        const heightSpan = Math.max(1, closeStartHeight - closeHeight);
        const widthProgress = Math.max(0, Math.min(1, (closeStartWidth - shellSurface.width) / widthSpan));
        const heightProgress = Math.max(0, Math.min(1, (closeStartHeight - shellSurface.height) / heightSpan));
        const progress = Math.min(widthProgress, heightProgress);
        const reveal = Math.max(0, Math.min(1, (progress - 0.65) / 0.35));
        return reveal * reveal * (3 - 2 * reveal);
    }
    property bool keyboardFocusReady: false
    // Hyprland returns focus to workspace clients on a workspace change,
    // even if a persistent layer-shell popup is still visible.
    property bool restoringWorkspaceFocus: false
    // The same visual bottom inset for every hub tab. Controls may exceed
    // the viewport, but that must scroll its content, not move navigation.
    readonly property real footerBottomClearance: theme.spacing5
    // A tall connected hub is clipped at the frame's rounded bottom corner.
    // The footer must clear that contour, not the unclipped backing rectangle.
    readonly property real visibleFooterBottom: frameVisible && screen ? Math.max(1, Math.min(shellSurface.height, FrameGeometry.hubBottomLimit(screen.width, screen.height, theme.frameThickness, theme.frameRounding) - topOffset)) : shellSurface.height

    // Precreate each hub view before its first invocation, including Media and
    // Weather. No destination evicts another or constructs on the keypress.
    property int activeSlot: -1
    readonly property Loader activeLoader: activeSlot === 0 ? contentLoaderA : activeSlot === 1 ? contentLoaderB : activeSlot === 2 ? contentLoaderC : activeSlot === 3 ? contentLoaderD : activeSlot === 4 ? contentLoaderE : null
    readonly property var loadedContent: activeLoader ? activeLoader.item : null
    // Prewarmed Controls retains the same width constraints while hidden.
    readonly property SystemContent controlsContent: contentLoaderB.item as SystemContent
    readonly property SystemContent systemContent: expansionState.currentName === "system" ? loadedContent as SystemContent : null
    readonly property NotificationContent activityContent: expansionState.currentName === "activity" ? loadedContent as NotificationContent : null
    readonly property WeatherContent weatherContent: expansionState.currentName === "weather" ? loadedContent as WeatherContent : null
    readonly property CalendarContent calendarContent: expansionState.currentName === "calendar" ? loadedContent as CalendarContent : null
    // The operation owner survives navigation; the contour belongs only
    // to the currently presented page, never another prewarmed loader.
    readonly property var operationOwner: loadedContent && loadedContent.foregroundBusy === true ? loadedContent : null
    readonly property bool loadingOperationVisible: expansionState.hasCurrent && !!operationOwner
    readonly property color loadingOperationColor: theme.progressColor
    readonly property MediaContent mediaContent: expansionState.currentName === "media" ? loadedContent as MediaContent : null
    property bool otherHelpOpen: false
    readonly property bool helpVisible: systemContent ? systemContent.helpOpen : (mediaContent ? mediaContent.helpOpen : otherHelpOpen)
    // Qt focus owns text entry. Every editor, including a newly added one,
    // suppresses hub navigation and its hints without registering with the host.
    KeyboardOwnership {
        id: keyboardOwner
        focusRoot: host.contentItem
    }
    readonly property bool textEditorFocused: keyboardOwner.textEditorFocused
    readonly property bool tabShortcutsEnabled: expansionState.hasCurrent && !helpVisible && !confirmationPending && !textEditorFocused && !(systemContent && systemContent.audioChooserOpen)
    readonly property bool confirmationPending: (!!systemContent && (systemContent.resetConfirmPending || systemContent.sessionConfirmationPending || systemContent.networkPasswordPending || systemContent.recordingDeletePending || systemContent.bluetoothForgetPending || systemContent.networkHotspotPending || systemContent.statusRevokePending)) || (!!activityContent && activityContent.clearConfirmPending)
    readonly property string escapeHintLabel: confirmationPending ? "Cancel" : ((systemContent && systemContent.detailSearchFocused) || (weatherContent && weatherContent.locationEditing)) ? "Exit search" : systemContent && systemContent.dashboardFocusActive ? "Exit focus" : helpVisible || detailVisible || (systemContent && systemContent.audioChooserOpen) || (activityContent && (activityContent.replyEditing || activityContent.policyOpen || activityContent.expandedGroupKey.length > 0)) ? "Back" : "Close"
    // Hub scrolling is a fallback only for views without their own paging
    // owner. Calendar, Activity and collection details consume paging locally.
    readonly property bool hostPageShortcutsEnabled: expansionState.hasCurrent && !helpVisible && !confirmationPending && !textEditorFocused && (expansionState.currentName === "weather" || expansionState.currentName === "media" || (expansionState.currentName === "system" && (!detailVisible || !!systemContent?.detailUsesHostPaging)))
    // Decide paging from the destination's usable space, not the animated
    // viewport: otherwise scroll hints change the footer height, which changes
    // the viewport and repeatedly switches those same hints on/off.
    readonly property real maximumVisibleHeight: frameVisible && screen ? Math.max(1, Math.min(viewportHeight, FrameGeometry.hubBottomLimit(screen.width, screen.height, theme.frameThickness, theme.frameRounding) - topOffset)) : viewportHeight
    readonly property real footerBaseHeight: footerHints.implicitHeight + (contextualHints.visible ? contextualHints.implicitHeight + theme.spacing2 : 0)
    readonly property real availablePageHeight: Math.max(1, maximumVisibleHeight - tabs.implicitHeight - tabs.anchors.topMargin - contentViewport.anchors.topMargin - contentViewport.anchors.bottomMargin - footerBottomClearance - footerBaseHeight)
    readonly property bool hostPageKeysAvailable: hostPageShortcutsEnabled && !!loadedContent && (loadedContent.layoutDestinationHeight !== undefined ? loadedContent.layoutDestinationHeight : loadedContent.implicitHeight) > availablePageHeight + 1 && (!systemContent || !systemContent.mixerOpen)
    readonly property bool hostScrollLettersAvailable: hostPageKeysAvailable && !(systemContent && systemContent.detailReservesScrollLetters)
    // Nested collections own their paging. All owners yield to focused text
    // input, while non-text modes keep their own explicit constraints.
    readonly property bool localPageKeysAvailable: expansionState.hasCurrent && !helpVisible && !confirmationPending && !textEditorFocused && (expansionState.currentName === "activity" && !!activityContent?.pageNavigationUseful || expansionState.currentName === "calendar" && !!calendarContent?.pageNavigationUseful || (systemContent && systemContent.detailUsesLocalPaging && systemContent.detailPageNavigationUseful))
    readonly property bool footerPageKeysAvailable: (hostPageKeysAvailable || localPageKeysAvailable) && !(calendarContent && calendarContent.calendarPickerOpen) && !(systemContent && (systemContent.mixerOpen || systemContent.audioChooserOpen))
    readonly property bool footerScrollLettersAvailable: footerPageKeysAvailable && (localPageKeysAvailable || hostScrollLettersAvailable)
    readonly property bool detailVisible: !!systemContent && systemContent.detailsVisible
    readonly property string helpCaption: systemContent ? systemContent.helpTitle : mediaContent ? "Now Playing controls" : expansionState.currentName === "activity" ? "Activity controls" : expansionState.currentName === "weather" ? "Weather controls" : "Home controls"
    readonly property var otherHelpKeys: expansionState.currentName === "activity" ? [
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.navigate_notifications"),
            action: "Navigate notifications"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.select_a_notification_group"),
            action: "Select a notification group"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.expand_group_or_open_selected_notification"),
            action: "Expand or collapse selected notification"
        },
        {
            key: host.runtime.shellHint("NotificationCard.open"),
            action: "Open selected notification, or expand when no default action exists"
        },
        {
            key: host.runtime.shellHint("NotificationCard.policy"),
            action: "Open / close app notification policy"
        },
        ...(activityContent && activityContent.policyOpen ? [
                {
                    key: host.runtime.shellHint("NotificationCard.popup"),
                    action: "Toggle app popups"
                },
                {
                    key: host.runtime.shellHint("NotificationCard.history"),
                    action: "Toggle app history"
                },
                {
                    key: host.runtime.shellHint("NotificationCard.silent"),
                    action: "Toggle quiet app"
                },
                {
                    key: host.runtime.shellHint("NotificationCard.criticalOnly"),
                    action: "Toggle critical-only alerts"
                },
                {
                    key: host.runtime.shellHint("NotificationCard.privatePreview"),
                    action: "Toggle private preview"
                },
                {
                    key: host.runtime.shellHint("NotificationCard.defaults"),
                    action: "Restore app defaults"
                }
            ] : []), ...(activityContent?.toolbarHelp || []),
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.dismiss_selected_notification"),
            action: "Dismiss selected notification"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.esc"),
            action: activityContent && activityContent.replyEditing ? "Return to Activity" : "Close Activity"
        }
    ] : expansionState.currentName === "weather" ? [
        {
            key: host.runtime.shellHint("WeatherContent.location"),
            action: "Change forecast location"
        },
        {
            key: host.runtime.shellHint("WeatherContent.units"),
            action: "Change weather units"
        },
        {
            key: host.runtime.shellHint("WeatherContent.refresh"),
            action: "Refresh forecast"
        },
        {
            key: host.runtime.shellHint("WeatherContent.reset"),
            action: "Restore weather defaults"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.scroll"),
            action: "Scroll forecast when overflowing"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.close_weather"),
            action: "Back / close weather"
        }
    ] : [
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.previous_next_month"),
            action: "Previous / next month"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.previous_next_day"),
            action: "Previous / next day"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.go_to_today"),
            action: "Go to today"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.open_forecast"),
            action: "Open forecast"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.choose_visible_calendars"),
            action: "Choose visible calendars"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.refresh_agenda"),
            action: "Refresh agenda"
        },
        {
            key: host.runtime.shellHint("ShellExpansionHost.legend.close_home"),
            action: "Close Home"
        }
    ]
    readonly property var helpKeys: [
        {
            key: host.runtime.shellHint("ShellExpansionHost.labels"),
            action: host.theme.showActionNames ? "Hide action labels" : "Show action labels"
        },
        ...(systemContent ? systemContent.helpBindings : mediaContent ? mediaContent.helpBindings : otherHelpKeys)]

    function toggleHelp(): void {
        if (confirmationPending)
            return;
        if (systemContent)
            systemContent.helpOpen = !systemContent.helpOpen;
        else if (mediaContent)
            mediaContent.helpOpen = !mediaContent.helpOpen;
        else
            otherHelpOpen = !otherHelpOpen;
    }

    function navigateBack(): void {
        if (!expansionState.hasCurrent)
            return;
        // Delegate to each visible page before consulting the hub's history.
        // This keeps confirmation, picker, reply and submenu cancellation in
        // the service/view that already owns those interactions.
        if (systemContent) {
            systemContent.navigateBack();
        } else if (helpVisible) {
            toggleHelp();
        } else if (mediaContent) {
            mediaContent.navigateBack();
        } else if (activityContent) {
            activityContent.navigateBack();
        } else if (weatherContent) {
            weatherContent.navigateBack();
        } else if (calendarContent) {
            calendarContent.navigateBack();
        } else {
            expansionState.back();
        }
    }

    function presentComponent(next: Component): void {
        if (!next) {
            if (activeLoader)
                activeLoader.opacity = 0;
            activeSlot = -1;
            return;
        }

        if (activeLoader && activeLoader.sourceComponent === next)
            return;

        const incoming = next === calendarComponent ? contentLoaderA : next === systemComponent ? contentLoaderB : next === activityComponent ? contentLoaderC : next === mediaComponent ? contentLoaderD : contentLoaderE;
        const previous = activeLoader;
        if (previous && previous !== incoming && expansionState.hasCurrent && contentExpanded && !closing)
            beginNavigationMorph(motion.morph);
        // Enable the destination before constructing its FocusScope. Its
        // onEngagedChanged requests keyboard focus during instantiation.
        activeSlot = incoming === contentLoaderA ? 0 : incoming === contentLoaderB ? 1 : incoming === contentLoaderC ? 2 : incoming === contentLoaderD ? 3 : 4;
        incoming.sourceComponent = next;
        // If startup incubation has not finished, finish this one loader
        // before fading away the last painted page.
        if (!incoming.item)
            incoming.asynchronous = false;
        contentViewport.contentY = 0;
        if (previous)
            previous.opacity = 0;
        // Retarget the current opacity on reversal; do not reset to zero.
        incoming.opacity = 1;
        geometryUpdate.restart();
        // An engaged page can request focus while its prewarmed Loader is still
        // disabled. Restore its local key sink as soon as the slot is enabled,
        // including when the previous page has not finished opening.
        if (expansionState.hasCurrent && incoming.item && !themeTerminalActive && !(incoming.item as Item).activeFocus)
            (incoming.item as Item).forceActiveFocus();
    }

    Timer {
        id: navigationLayoutHold
        // Readiness is a separate deadline from the navigation animation.
        // A slow Loader must not exhaust its transition before it can be
        // measured; release the freeze only if the destination truly stalls.
        interval: Math.max(1000, 4 * host.navigationMorphDuration)
        onTriggered: {
            if (host.navigationMorphPending)
                host.finishNavigationMorph();
        }
    }

    function onLoaderReady(loader: Loader): void {
        geometryUpdate.restart();
        if (contentLoaderA.item && contentLoaderB.item && contentLoaderC.item)
            (contentLoaderB.item as SystemContent).prewarmDetails();
        if (activeLoader !== loader || !expansionState.hasCurrent)
            return;
        Qt.callLater(() => {
            if (host.expansionState.hasCurrent && host.activeLoader === loader && loader.item)
                (loader.item as Item).forceActiveFocus();
        });
    }

    onCurrentComponentChanged: {
        otherHelpOpen = false;
        presentComponent(currentComponent);
    }
    Component.onCompleted: {
        presentComponent(currentComponent);
        // Prepare every hub destination during shell startup; their instances
        // persist across closure, rather than constructing on the first key.
        Qt.callLater(() => {
            contentLoaderA.sourceComponent = calendarComponent;
            contentLoaderB.sourceComponent = systemComponent;
            contentLoaderC.sourceComponent = activityComponent;
            contentLoaderD.sourceComponent = mediaComponent;
            contentLoaderE.sourceComponent = weatherComponent;
        });
    }

    readonly property Component currentComponent: {
        switch (expansionState.currentName) {
        case "media":
            return mediaComponent;
        case "system":
            return systemComponent;
        case "calendar":
            return calendarComponent;
        case "weather":
            return weatherComponent;
        case "activity":
            return activityComponent;
        default:
            return null;
        }
    }
    readonly property string currentTab: expansionState.currentName === "activity" ? "activity" : expansionState.currentName === "calendar" || expansionState.currentName === "weather" ? "home" : "controls"
    // Commit a measured width/height pair once per layout pass. Holding the
    // last valid pair avoids retargeting the contour at temporary implicit
    // sizes while a prewarmed page or nested detail changes its layout.
    property size measuredContentSize: Qt.size(0, 0)
    readonly property real contentWidth: measuredContentSize.width > 0 ? measuredContentSize.width : expansionState.originWidth
    // A detail which animates its own layout is the height owner. Bypassing
    // the cached destination avoids a second, delayed bottom-edge animation.
    readonly property bool inlineHeightActive: contentRevealed && !closing && !navigationMorphActive && !labelMorphSurfaceActive && (loadedContent?.animatedContentHeight || 0) > 0
    readonly property real contentChromeHeight: tabs.implicitHeight + hubFooter.implicitHeight + (contextualHints.visible ? contextualHints.implicitHeight + theme.spacing2 : 0) + tabs.anchors.topMargin + contentViewport.anchors.topMargin + contentViewport.anchors.bottomMargin + footerBottomClearance
    readonly property real contentHeight: inlineHeightActive ? loadedContent.animatedContentHeight + contentChromeHeight : measuredContentSize.height > 0 ? measuredContentSize.height : expansionState.originHeight

    function updateContentGeometry(force: bool): void {
        // The shared label phase already owns the silhouette. Layout
        // notifications emitted by its painted child heights must not change
        // the measured target until the transaction has settled.
        if (labelMorphSurfaceActive && !force)
            return;
        if (!expansionState.hasCurrent || closing || !loadedContent || loadedContent.geometryReady === false || loadedContent.implicitWidth <= 0 || loadedContent.implicitHeight <= 0)
            return;
        const width = Math.max(loadedContent.implicitWidth, 600) + theme.spacing4 * 2;
        const destinationHeight = loadedContent.layoutDestinationHeight !== undefined ? loadedContent.layoutDestinationHeight : loadedContent.implicitHeight;
        const height = destinationHeight + contentChromeHeight;
        measuredContentSize = Qt.size(width, height);
        // First reveal waits for real destination geometry, never a compact
        // or partially measured fallback. Ordinary page changes stay expanded.
        contentExpanded = true;
    }

    Timer {
        id: geometryUpdate
        interval: 0
        repeat: false
        onTriggered: {
            host.updateContentGeometry();
            if (host.navigationMorphPending && host.loadedContent && host.loadedContent.geometryReady !== false)
                host.commitNavigationMorph();
            else if (host.navigationMorphActive && !host.navigationMorphPending) {
                // Re-measured detail contents update the destination, not the
                // origin or the shared progress of an in-flight morph.
                host.navigationToWidth = host.targetWidth;
                host.navigationToHeight = host.targetHeight;
            }
        }
    }

    Binding {
        target: host.controlsContent
        property: "dashboardWidthBudget"
        value: Math.max(1, Math.min(host.controlsPreferredWidth, host.viewportWidth - host.theme.spacing4 * 2))
        when: !!host.controlsContent
    }

    Binding {
        target: host.controlsContent
        property: "detailWidthLimit"
        value: Math.max(1, host.viewportWidth - host.theme.spacing4 * 2)
        when: !!host.controlsContent
    }

    Connections {
        target: host.systemContent
        function onDetailSubviewTransitionStarting(): void {
            if (!host.expansionState.hasCurrent || host.expansionState.currentName !== "system" || !host.contentExpanded || host.closing)
                return;
            if (!host.navigationMorphActive)
                host.beginNavigationMorph(host.motion.morph);
            geometryUpdate.restart();
        }
        function onCurrentDetailChanged(): void {
            contentViewport.contentY = 0;
        }
        function onPresentedDetailChanged(): void {
            contentViewport.contentY = 0;
            if (!host.expansionState.hasCurrent || host.expansionState.currentName !== "system" || !host.contentExpanded || host.closing)
                return;
            // Detail views reuse the Controls loader. Capture the current
            // silhouette before their new implicit sizes can restart a height
            // Behavior, then reveal the settled target in one shared phase.
            // A detail subview can already own this morph. Continue that
            // transaction rather than restarting from an intermediate frame.
            if (!host.navigationMorphActive)
                host.beginNavigationMorph(host.motion.normal);
            // Commit after the detail's new layout has propagated. Starting
            // immediately can consume animation time against the old height.
            geometryUpdate.restart();
        }
        function onRevealContent(top: real, bottom: real): void {
            host.revealContent(top, bottom);
        }
        function onThemeTerminalActiveChanged(active: bool): void {
            host.themeTerminalActive = active;
        }
    }

    Connections {
        target: host.appearance
        function onShowActionNamesChanged(): void {
            geometryUpdate.restart();
        }
    }
    Connections {
        target: host.motion
        function onLabelMorphStarting(): void {
            if (host.navigationMorphActive)
                host.finishNavigationMorph();
            if (host.expansionState.hasCurrent && host.contentExpanded && !host.closing) {
                const paintedWidth = shellSurface.width;
                const paintedHeight = shellSurface.height;
                host.labelMorphReleasing = false;
                host.labelMorphView = host.expansionState.currentName;
                host.labelMorphFromWidth = paintedWidth;
                host.labelMorphToWidth = paintedWidth;
                host.labelMorphFromHeight = paintedHeight;
                host.labelMorphToHeight = paintedHeight;
                host.labelMorphActive = true;
            } else {
                host.labelMorphActive = false;
            }
        }
        function onLabelMorphCommitted(): void {
            if (!host.labelMorphActive)
                return;
            host.updateContentGeometry(true);
            host.labelMorphToWidth = host.targetWidth;
            host.labelMorphToHeight = host.targetHeight;
            // The destination is committed once. A later binding pass must
            // not move the endpoint while tiles and contour share this phase.
        }
        function onLabelMorphFinished(): void {
            // The committed endpoint is already measured. A finished signal
            // can precede the last child paint: sampling that intermediate
            // height here makes the lower contour briefly reverse direction.
            // Qt can deliver the animation's finished signal before bindings
            // have painted the final frame. Keep the shared contour owner for
            // that last layout pass rather than restarting a height Behavior.
            const revision = host.motion.labelMorphRevision;
            Qt.callLater(() => {
                // This release belongs only to the page whose Labels morph
                // just finished. A queued callback must never disable the
                // height animation of a subsequently closed or opened hub.
                if (revision !== host.motion.labelMorphRevision || !host.labelMorphActive || !host.expansionState.hasCurrent || host.closing || host.expansionState.currentName !== host.labelMorphView)
                    return;
                host.labelMorphReleasing = true;
                host.labelMorphActive = false;
            });
        }
    }

    Connections {
        target: host.loadedContent
        ignoreUnknownSignals: true
        function onGeometryReadyChanged(): void {
            geometryUpdate.restart();
        }
        function onImplicitWidthChanged(): void {
            geometryUpdate.restart();
        }
        function onImplicitHeightChanged(): void {
            geometryUpdate.restart();
        }
    }
    // One terminal silhouette per visual mode. Never derive the closing
    // endpoint from the outgoing tab's dimensions or its original trigger.
    readonly property real compactWidth: barVisible ? Math.max(1, dockOrigin.width || expansionState.originWidth || 40) : frameVisible ? Math.max(64, theme.radiusPanel * 2) : 64
    readonly property real compactHeight: barVisible ? Math.max(1, dockOrigin.height || expansionState.originHeight || 40) : frameVisible ? Math.max(2, theme.frameThickness * 0.6) : 32
    // Keep the hidden shell at its dock geometry after finishClose() clears
    // expansionState.origin*. Otherwise it shrinks to 1×1 between openings,
    // making the next reveal start from an unrelated intermediate silhouette.
    readonly property real targetWidth: contentExpanded ? Math.max(contentWidth, expansionState.originWidth) : closing ? closeWidth : compactWidth
    readonly property real targetHeight: contentExpanded ? Math.max(contentHeight, expansionState.originHeight) : closing ? closeHeight : compactHeight
    // Keep the layer as small as the hub's compositor-safe viewport.
    // A fullscreen transparent backing needlessly multiplies blur work
    // when Frosted Glass is enabled, especially on high-DPI displays.
    // Keep the detail viewport stable across the gallery's inner morph;
    // the top inset still follows the frame/bar visibility policy.
    readonly property real controlsPreferredWidth: screen ? Math.max(theme.controlsDetailWidth, Math.min(1340, screen.width * 0.54)) : theme.controlsDetailWidth
    readonly property real viewportWidth: screen ? Math.max(1, Math.min(screen.width - theme.spacing4 * 2, controlsPreferredWidth + theme.spacing4 * 2)) : 1
    readonly property real viewportHeight: screen ? Math.max(1, screen.height - topOffset - theme.spacing4) : 1
    // Every hub page expands and contracts around the same center. Moving
    // horizontally toward an individual tile makes unrelated views appear to
    // slide from different edges instead of sharing one motion origin.
    readonly property real animatedSurfaceCenter: viewportWidth / 2

    screen: expansionState.screen || Quickshell.screens[0]
    visible: true
    updatesEnabled: true
    color: "transparent"
    focusable: expansionState.hasCurrent && !themeTerminalActive
    exclusionMode: ExclusionMode.Ignore
    implicitWidth: Math.max(1, viewportWidth)
    implicitHeight: Math.max(1, viewportHeight)

    anchors {
        top: true
        left: true
    }

    margins {
        top: host.topOffset
        left: screen ? (screen.width - viewportWidth) / 2 : 0
    }

    WlrLayershell.namespace: "desktop-shell-expansion"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: expansionState.hasCurrent && !themeTerminalActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    PopupSurfaceLifecycle {
        id: surfaceLifecycle
        prewarm: true
        popup: host
        exposed: host.expansionState.hasCurrent || host.closing
        interactiveItem: shellSurface
        fullWidth: Math.max(1, host.viewportWidth)
        fullHeight: Math.max(1, host.viewportHeight)
    }
    mask: surfaceLifecycle.inputRegion

    function navigate(destination: string): void {
        if (confirmationPending)
            return;
        const next = destination === "home" ? "calendar" : destination === "activity" ? "activity" : "system";
        if (next === expansionState.currentName) {
            if (next === "system" && detailVisible) {
                expansionState.navigate(next);
            }
            return;
        }

        expansionState.navigate(next);
    }

    function cycleTab(direction: int): void {
        const destinations = ["home", "controls", "activity"];
        const index = destinations.indexOf(currentTab);
        navigate(destinations[(index + direction + destinations.length) % destinations.length]);
    }

    function pageContent(direction: int): void {
        const limit = Math.max(0, contentViewport.contentHeight - contentViewport.height);
        contentViewport.contentY = Math.max(0, Math.min(limit, contentViewport.contentY + direction * Math.max(1, contentViewport.height * 0.8)));
    }

    function revealContent(top: real, bottom: real): void {
        const limit = Math.max(0, contentViewport.contentHeight - contentViewport.height);
        const margin = theme.spacing3;
        const nextY = bottom + margin > contentViewport.contentY + contentViewport.height ? bottom + margin - contentViewport.height : top - margin < contentViewport.contentY ? top - margin : contentViewport.contentY;
        contentViewport.contentY = Math.max(0, Math.min(limit, nextY));
    }

    // Controls and Now Playing already consume '?' in their own focus scopes.
    // Give Home, Weather and Activity the same key and contextual overlay.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpOpen")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.expansionState.hasCurrent && !host.confirmationPending && !host.textEditorFocused && !host.systemContent && !host.mediaContent
        onActivated: host.toggleHelp()
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpClose")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen && !host.systemContent && !host.mediaContent
        onActivated: host.otherHelpOpen = false
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpDown")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpUp")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(-1)
    }

    // A shell-wide presentation action is not a new per-widget shortcut bank.
    // The higher-priority focused editor and confirmation keep their keys.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.labels")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.expansionState.hasCurrent && !host.systemContent && !host.mediaContent && !host.helpVisible && !host.confirmationPending && !host.textEditorFocused
        onActivated: host.appearance.toggleLabels()
    }

    // Home, Weather and Activity use the shared Help viewer rather than
    // their own key sink. Match the Controls and Now Playing scroll keys.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpArrowUp")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(-1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpArrowDown")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpPageUp")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(-4)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpPageDown")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(4)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpPgUp")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(-4)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.helpPgDown")
        context: Qt.ApplicationShortcut
        enabled: host.otherHelpOpen
        onActivated: scopedHelp.scrollHints(4)
    }

    // Native Tab focus can move from Controls' key sink to sibling buttons.
    // Intercept Escape at the window, not only at the key sink, while a
    // dashboard action has focus. Normal Escape remains routed by the view.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.back")
        autoRepeat: false
        context: Qt.WindowShortcut
        enabled: !!host.systemContent && host.systemContent.dashboardFocusActive && host.expansionState.hasCurrent
        onActivated: host.systemContent.navigateBack()
    }

    // Controls owns its own key-down dispatch; do not let Qt's application-wide
    // shortcut intercept a different direct action during a detail transition.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.closeAll")
        autoRepeat: false
        context: Qt.WindowShortcut
        enabled: host.expansionState.hasCurrent && !host.confirmationPending && !host.systemContent
        onActivated: host.expansionState.close()
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.pageDown")
        context: Qt.ApplicationShortcut
        enabled: host.hostPageKeysAvailable
        onActivated: host.pageContent(1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.pageUp")
        context: Qt.ApplicationShortcut
        enabled: host.hostPageKeysAvailable
        onActivated: host.pageContent(-1)
    }

    // Tab navigation keeps the same direction and hint as workspace navigation.
    // Nested details remain navigable unless an editor or confirmation owns input.
    Shortcut {
        sequence: host.runtime.shortcutHint("hubPrevious")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.tabShortcutsEnabled && host.runtime.shortcutHint("hubPrevious").length > 0
        onActivated: host.cycleTab(-1)
    }

    Shortcut {
        sequence: host.runtime.shortcutHint("hubNext")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.tabShortcutsEnabled && host.runtime.shortcutHint("hubNext").length > 0
        onActivated: host.cycleTab(1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.stopRecording")
        autoRepeat: false
        context: Qt.ApplicationShortcut
        enabled: host.expansionState.hasCurrent && host.recordingState.capturing
        onActivated: host.recordingStopRequested()
    }

    // Root Controls scrolling yields to foreground details, which own their
    // own navigation and action assignments.
    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.controlsPageUp")
        context: Qt.ApplicationShortcut
        enabled: host.hostScrollLettersAvailable
        onActivated: host.pageContent(-1)
    }

    Shortcut {
        sequence: host.runtime.shellSequence("ShellExpansionHost.controlsPageDown")
        context: Qt.ApplicationShortcut
        enabled: host.hostScrollLettersAvailable
        onActivated: host.pageContent(1)
    }

    function restoreKeyboardAfterWorkspace(): void {
        if (!expansionState.hasCurrent || themeTerminalActive)
            return;
        focusGrabLost.stop();
        restoringWorkspaceFocus = true;
        keyboardFocusReady = false;
        // Release and reacquire the compositor's keyboard grab AFTER the
        // workspace switch; re-focusing a QML child alone cannot restore a
        // Wayland keyboard focus that Hyprland moved to a workspace client.
        workspaceFocusRestart.restart();
    }

    Timer {
        id: focusGrabLost
        interval: 170
        repeat: false
        onTriggered: {
            if (host.expansionState.hasCurrent && !host.restoringWorkspaceFocus && !host.themeTerminalActive)
                host.expansionState.close();
        }
    }

    Timer {
        id: workspaceFocusRestart
        interval: 35
        repeat: false
        onTriggered: {
            if (!host.expansionState.hasCurrent || host.themeTerminalActive) {
                host.restoringWorkspaceFocus = false;
                return;
            }
            host.restoringWorkspaceFocus = false;
            Qt.callLater(() => {
                if (host.expansionState.hasCurrent && host.loadedContent)
                    host.loadedContent.forceActiveFocus();
            });
        }
    }

    Connections {
        target: Hyprland
        function onFocusedWorkspaceChanged(): void {
            host.restoreKeyboardAfterWorkspace();
        }
    }

    onBarVisibleChanged: restoreKeyboardAfterWorkspace()
    onFrameVisibleChanged: restoreKeyboardAfterWorkspace()

    // Focus only the expansion surface at first. Hyprland may otherwise
    // select the non-keyboard-focusable bar when a grab initially registers
    // multiple committed surfaces. Admit the bar after this window acquires
    // focus so clicks can still switch tabs without dismissing the hub.
    Connections {
        target: host.contentItem ? host.contentItem.Window.window : null

        function onActiveChanged(): void {
            if (host.contentItem.Window.window.active && host.expansionState.hasCurrent) {
                focusGrabLost.stop();
                host.keyboardFocusReady = true;
            }
        }

        // Qt can return focus to the window root after changing an enabled
        // prewarmed Loader. Reclaim only that unowned focus, never a field or
        // another control which deliberately owns the active item.
        function onActiveFocusItemChanged(): void {
            const window = host.contentItem.Window.window;
            if (!window.active || window.activeFocusItem !== window.contentItem || !host.expansionState.hasCurrent || host.themeTerminalActive)
                return;
            Qt.callLater(() => {
                if (window.active && window.activeFocusItem === window.contentItem && host.expansionState.hasCurrent && !host.themeTerminalActive && host.loadedContent)
                    host.loadedContent.forceActiveFocus();
            });
        }
    }

    HyprlandFocusGrab {
        active: host.expansionState.hasCurrent && host.backingWindowVisible && !host.themeTerminalActive && !host.restoringWorkspaceFocus
        windows: host.keyboardFocusReady && host.barVisible ? [host].concat(host.barWindows) : [host]
        onCleared: {
            if (!host.themeTerminalActive && !host.restoringWorkspaceFocus)
                focusGrabLost.restart();
        }
    }

    property int closeRetryCount: 0
    function finishCloseIfSettled(): void {
        if (expansionState.hasCurrent || !closing)
            return;
        // QML animations may be interrupted by rendering stalls or mode
        // changes. Check the actual silhouette before releasing the frame.
        const widthGoal = Math.min(viewportWidth, closeWidth);
        const heightGoal = Math.min(viewportHeight, closeHeight);
        if (Math.abs(shellSurface.width - widthGoal) > 0.75 || Math.abs(shellSurface.height - heightGoal) > 0.75) {
            if (++closeRetryCount <= Math.max(4, Math.ceil(motion.morph / 16))) {
                closeTimer.interval = 16;
                closeTimer.restart();
                return;
            }
        }
        closing = false;
        expansionState.finishClose();
        measuredContentSize = Qt.size(0, 0);
        contentRevealed = false;
    }

    Timer {
        id: closeTimer
        interval: host.motion.morph
        repeat: false
        onTriggered: host.finishCloseIfSettled()
    }

    Connections {
        target: host.expansionState

        function onCurrentNameChanged(): void {
            // A page change cannot inherit another view's Labels handoff.
            host.labelMorphReleasing = false;
            host.labelMorphActive = false;
        }

        function onHasCurrentChanged(): void {
            if (host.navigationMorphActive)
                host.finishNavigationMorph();
            // Labels only owns the contour while its page is open. Leaving
            // this true disables the height Behavior during the next open,
            // producing a full-height, compact-width rectangle.
            host.labelMorphReleasing = false;
            host.labelMorphActive = false;
            host.keyboardFocusReady = false;
            if (!host.expansionState.hasCurrent) {
                host.otherHelpOpen = false;
                workspaceFocusRestart.stop();
                focusGrabLost.stop();
                host.restoringWorkspaceFocus = false;
            }
            if (host.expansionState.hasCurrent) {
                const reversingClose = host.closing;
                // First open and interrupted close share one measured
                // width/height phase, just like detail/page navigation.
                // Two independent Behaviors can start on different frames.
                host.beginNavigationMorph(host.motion.morph);
                closeTimer.stop();
                host.closeRetryCount = 0;
                host.closing = false;
                host.themeTerminalActive = false;
                // Reversals expand directly from the geometry on screen;
                // toggling through the compact target introduces a snap.
                host.contentExpanded = reversingClose;
                geometryUpdate.restart();
            } else if (host.visible) {
                host.closeStartWidth = shellSurface.width;
                host.closeStartHeight = shellSurface.height;
                host.closeLayoutWidth = shellSurface.contentLayoutWidth;
                host.closeLayoutHeight = shellSurface.contentLayoutHeight;
                // Freeze these endpoint dimensions before content can change
                // while the exit geometry is already in flight.
                host.closeWidth = Math.max(1, host.compactWidth);
                host.closeHeight = Math.max(1, host.compactHeight);
                host.closing = true;
                host.closeRetryCount = 0;
                host.contentExpanded = false;
                closeTimer.interval = host.motion.morph;
                closeTimer.restart();
            }
        }
    }

    ShellSurface {
        id: shellSurface

        // The centre moves independently of width so the two morph curves do
        // not repeatedly restart each other as the target's width changes.
        x: Math.max(0, Math.min(host.viewportWidth - width, host.animatedSurfaceCenter - width / 2))
        y: 0
        width: Math.min(host.viewportWidth, host.labelMorphSurfaceActive ? host.labelMorphFromWidth + (host.labelMorphToWidth - host.labelMorphFromWidth) * host.motion.labelMorphProgress : host.navigationMorphActive ? host.navigationFromWidth + (host.navigationToWidth - host.navigationFromWidth) * host.navigationMorphProgress : host.targetWidth)
        height: Math.min(host.viewportHeight, host.labelMorphSurfaceActive ? host.labelMorphFromHeight + (host.labelMorphToHeight - host.labelMorphFromHeight) * host.motion.labelMorphProgress : host.navigationMorphActive ? host.navigationFromHeight + (host.navigationToHeight - host.navigationFromHeight) * host.navigationMorphProgress : host.targetHeight)
        // The clipping silhouette morphs, but the content is laid out at
        // its destination size rather than reflowing on every frame.
        contentLayoutWidth: Math.max(1, Math.min(host.viewportWidth, host.closing ? host.closeLayoutWidth : Math.max(host.contentWidth, host.expansionState.originWidth)))
        contentLayoutHeight: Math.max(1, Math.min(host.viewportHeight, host.closing ? host.closeLayoutHeight : Math.max(host.contentHeight, host.expansionState.originHeight)))
        clip: true
        // Keep the backing surface visible until the closing geometry finishes.
        opacity: host.expansionState.hasCurrent || (host.closing && (host.frameVisible || host.barVisible)) ? 1 : host.closing ? Math.max(0, Math.min(1, (width - host.closeWidth) / Math.max(1, host.closeStartWidth - host.closeWidth) * 2)) : 0

        Behavior on width {
            enabled: !host.labelMorphSurfaceActive && !host.navigationMorphActive
            NumberAnimation {
                duration: host.motion.morph
                easing.type: host.motion.morphType
                easing.bezierCurve: host.motion.morphCurve
            }
        }
        Behavior on height {
            enabled: !host.labelMorphSurfaceActive && !host.navigationMorphActive && !host.labelMorphReleasing && !host.inlineHeightActive
            NumberAnimation {
                duration: host.motion.morph
                easing.type: host.motion.morphType
                easing.bezierCurve: host.motion.morphCurve
            }
        }

        Behavior on opacity {
            Anim {
                motion: host.motion
                type: Anim.FastEffects
            }
        }

        theme: host.theme
        motion: host.motion
        surfaceLayer: ShellSurface.Pane
        frameConnected: host.frameVisible
        // The same background colour in both modes prevents a visible dark
        // flash when the connected frame is toggled around an open panel.
        // The frame outline and this attached surface share one background.
        // Its fill fades with the frame connection, so the frame alone owns
        // the tint and blur once the contour joins up.
        fillColor: host.theme.background
        luminous: false
        luminousColor: host.theme.textStrong
        lightIntensity: 0.22
        elevated: true
        // The old double-offset silhouette produced grey corner blobs on
        // light backgrounds. The panel already has a continuous contour.
        shadowStrength: 0
        cornerRadius: host.contentExpanded ? host.theme.radiusPanel : Math.min(host.theme.radiusPanel, (host.closing ? host.closeHeight : host.barVisible ? host.expansionState.originHeight : host.compactHeight) / 2)
        borderColor: Qt.rgba(host.theme.textStrong.r, host.theme.textStrong.g, host.theme.textStrong.b, 0.14)
        borderWidth: host.frameVisible ? 0 : host.theme.borderThin

        Behavior on cornerRadius {
            enabled: host.contentExpanded || host.closing

            NumberAnimation {
                duration: host.motion.morph
                easing.type: host.motion.morphType
                easing.bezierCurve: host.motion.morphCurve
            }
        }

        // Header chrome follows the live silhouette, not the destination
        // page. Once enough room exists it remains visible during page morphs.
        readonly property real headerReveal: {
            const minimumWidth = Math.max(1, Math.min(host.viewportWidth, 600 + host.theme.spacing4 * 2));
            const minimumHeight = tabs.implicitHeight + host.theme.spacing3 * 2;
            const fraction = Math.min(width / minimumWidth, height / minimumHeight);
            return host.chromeOpacity * Math.max(0, Math.min(1, (fraction - 0.68) / 0.30));
        }

        // Geometry-gated reveal is only for the first opening. Once revealed,
        // the page crossfade owns opacity independently of destination size.
        readonly property real openingReveal: {
            const widthGoal = Math.max(1, Math.min(host.viewportWidth, host.contentWidth));
            const heightGoal = Math.max(1, Math.min(host.viewportHeight, host.contentHeight));
            const fraction = Math.min(width / widthGoal, height / heightGoal);
            return host.chromeOpacity * Math.max(0, Math.min(1, (fraction - 0.68) / 0.30));
        }
        readonly property real contentReveal: host.contentRevealed ? host.chromeOpacity : openingReveal
        onOpeningRevealChanged: {
            if (host.expansionState.hasCurrent && host.measuredContentSize.width > 0 && openingReveal >= 0.99)
                host.contentRevealed = true;
        }
    }

    ContentClipItem {
        id: contentClip
        // Fixed scene-graph parent: changing this clip never moves the large
        // loaded page subtree when the smaller visible silhouette morphs.
        width: host.viewportWidth
        transformOrigin: Item.TopLeft
        clipBounds: Qt.rect(shellSurface.x, shellSurface.y, shellSurface.width, shellSurface.height)

        Item {
            id: contentFrame
            width: shellSurface.contentLayoutWidth
            height: shellSurface.contentLayoutHeight
            x: host.animatedSurfaceCenter - width / 2
            y: 0

            HubTabs {
                id: tabs
                // Keep Back and Help clickable while contextual help overlays
                // the content; inactive tabs do not intercept modal actions.
                z: 250
                opacity: shellSurface.headerReveal
                visible: opacity > 0.01
                enabled: host.contentExpanded && opacity > 0.5
                // Compensate for the destination-sized parent. Both outer
                // buttons and the tab track follow the live morph each frame.
                x: shellSurface.x - contentFrame.x + host.theme.spacing4
                width: Math.max(0, shellSurface.width - host.theme.spacing4 * 2)
                anchors {
                    top: parent.top
                    topMargin: host.theme.spacing3
                }
                runtime: host.runtime
                theme: host.theme
                motion: host.motion
                currentTab: host.currentTab
                helpOpen: host.helpVisible
                backLabel: host.escapeHintLabel
                onTabRequested: destination => host.navigate(destination)
                onBackRequested: host.navigateBack()
                onHelpRequested: host.toggleHelp()
                tabsEnabled: !host.confirmationPending
                helpEnabled: !host.confirmationPending
                labelsEnabled: !host.helpVisible && !host.confirmationPending && !host.textEditorFocused && !host.systemContent?.scopedResetOpen
                onLabelsRequested: host.appearance.toggleLabels()
            }

            Column {
                id: contextualHints
                z: 250
                opacity: shellSurface.contentReveal
                width: Math.max(1, parent.width - host.theme.spacing3 * 2)
                height: implicitHeight
                readonly property bool dashboardHintsAvailable: host.systemContent !== null && host.expansionState.currentName === "system" && !host.detailVisible && !host.helpVisible && widgetOverflow.presentedHints.some(hint => hint && hint.shortcut && hint.visible !== false)
                readonly property bool detailHintsAvailable: host.expansionState.hasCurrent && !host.helpVisible && !host.confirmationPending && contextOverflow.presentedHints.length > 0
                visible: dashboardHintsAvailable || detailHintsAvailable
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.max(0, hubFooter.y - height - host.theme.spacing2)
                spacing: host.theme.spacing1
                onImplicitHeightChanged: geometryUpdate.restart()
                onVisibleChanged: geometryUpdate.restart()

                KeyHintStrip {
                    id: widgetOverflow
                    visible: contextualHints.dashboardHintsAvailable
                    width: Math.max(1, parent.width - host.theme.spacing3 * 2)
                    runtime: host.runtime
                    theme: host.theme
                    hints: host.systemContent?.dashboardOverflowHints || []
                }

                KeyHintStrip {
                    id: contextOverflow
                    width: Math.max(1, parent.width - host.theme.spacing3 * 2)
                    runtime: host.runtime
                    theme: host.theme
                    hints: []
                    ownerRoot: host.loadedContent
                    includeDisplacedActions: true
                    visible: contextualHints.detailHintsAvailable
                }
            }

            Rectangle {
                z: 249
                visible: contextualHints.visible
                opacity: shellSurface.contentReveal
                x: contextualHints.x + (contextualHints.width - width) / 2
                y: contextualHints.y - host.theme.spacing2
                width: Math.min(contextualHints.width, Math.max(1, widgetOverflow.visible ? widgetOverflow.oneLineWidth : 0, contextOverflow.visible ? contextOverflow.oneLineWidth : 0) + host.theme.spacing4 * 2)
                height: contextualHints.height + host.theme.spacing2 * 2
                radius: host.theme.radiusMedium
                color: host.theme.expressiveSurface
                border.width: host.theme.borderThin
                border.color: host.theme.subtleBorder
            }

            // The same raised material as Controls groups keeps footer key hints
            // readable without leaving them on the darker frame backing. This is
            // a static fill, not another blurred or animated layer.
            Rectangle {
                id: footerSurface
                z: 250
                opacity: shellSurface.contentReveal
                x: hubFooter.x + (hubFooter.width - width) / 2
                y: hubFooter.y - host.theme.spacing2
                width: Math.min(hubFooter.width, Math.max(1, Math.max(footerHints.implicitWidth, hubFooter.scrollHintsVisible ? footerScrollHints.implicitWidth : 0) + host.theme.spacing4 * 2))
                height: hubFooter.height + host.theme.spacing2 * 2
                radius: host.theme.radiusMedium
                color: host.theme.expressiveSurface
                border.width: host.theme.borderThin
                border.color: host.theme.subtleBorder
                Behavior on width {
                    Anim {
                        motion: host.motion
                        type: Anim.DefaultSpatial
                    }
                }
            }

            Column {
                id: hubFooter
                z: 250
                opacity: shellSurface.contentReveal
                width: Math.max(1, parent.width - host.theme.spacing3 * 2)
                height: implicitHeight
                anchors.horizontalCenter: parent.horizontalCenter
                // Anchor to the *painted* silhouette, never the cached content
                // layout: Controls can exceed the screen and get clipped. The
                // navigation pill needs exactly the same visible bottom gap as
                // the shorter Home, Now Playing and Activity panels.
                y: Math.max(0, host.visibleFooterBottom - height - host.footerBottomClearance)
                spacing: host.theme.spacing1
                onImplicitHeightChanged: geometryUpdate.restart()

                // Footer paging hints belong to the current navigation owner,
                // including nested collections, not only to overflowing pages.
                readonly property bool scrollHintsVisible: host.footerPageKeysAvailable

                Row {
                    id: footerHints
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: host.theme.keyHintGroupGap

                    Repeater {
                        model: (host.tabShortcutsEnabled ? [
                                {
                                    shortcut: host.runtime.shortcutHint("hubPrevious"),
                                    label: "Previous"
                                },
                                {
                                    shortcut: host.runtime.shortcutHint("hubNext"),
                                    label: "Next"
                                }
                            ].filter(item => item.shortcut.length > 0) : []).concat([
                            {
                                shortcut: host.runtime.shellHint("ShellExpansionHost.closeAll"),
                                label: "Close all"
                            }
                        ])
                        delegate: KeyHint {
                            required property var modelData
                            shortcut: modelData.shortcut
                            label: modelData.label
                            runtime: host.runtime
                            theme: host.theme
                            compact: true
                            anchors.verticalCenter: footerHints.verticalCenter
                        }
                    }
                }

                Row {
                    id: footerScrollHints
                    visible: hubFooter.scrollHintsVisible
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: host.theme.spacing1

                    KeyHint {
                        visible: host.footerScrollLettersAvailable
                        shortcut: host.runtime.shellHint("ShellExpansionHost.scroll")
                        label: "Scroll"
                        runtime: host.runtime
                        theme: host.theme
                        compact: true
                    }
                    KeyHint {
                        shortcut: host.runtime.shellHint("ShellExpansionHost.page")
                        label: host.calendarContent ? "Events" : "Page"
                        runtime: host.runtime
                        theme: host.theme
                        compact: true
                    }
                }
            }

            // Feather the actual viewport without a stored raster mask.
            EdgeFeatherMask {
                id: helpBlurMask
                anchors.fill: contentViewport
                active: scopedHelp.visible && host.theme.shellGlassEnabled
            }

            Flickable {
                id: contentViewport
                opacity: shellSurface.contentReveal * (host.theme.shellGlassEnabled ? 1 - scopedHelp.opacity * 0.56 : 1)
                enabled: !host.otherHelpOpen
                // The viewport follows the painted contour, not the page's
                // destination layout. Its children keep their own fixed widths
                // and are centred behind this moving, always-on clip.
                x: shellSurface.x - contentFrame.x + host.theme.spacing4
                width: Math.max(0, shellSurface.width - host.theme.spacing4 * 2)
                anchors {
                    top: tabs.bottom
                    bottom: contextualHints.visible ? contextualHints.top : hubFooter.top
                    topMargin: host.theme.spacing3
                    // Every view clears the shared navigation footer by the same amount.
                    bottomMargin: host.theme.spacing3 + host.theme.spacing4
                }
                clip: true
                // Blur the viewport's own composited output. An offscreen copy
                // drawn elsewhere changes the relative geometry of scaled and
                // scrolling children, and can expose the hub's corner contour.
                layer.enabled: scopedHelp.visible && host.theme.shellGlassEnabled
                layer.smooth: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: scopedHelp.opacity
                    blurMax: 48
                    maskEnabled: true
                    maskSource: helpBlurMask
                    autoPaddingEnabled: false
                }
                // Each prewarmed page keeps its own measured layout. The live
                // contour clips the crossfade; never miniaturise the outgoing
                // page to fit a different destination.
                contentWidth: width
                contentHeight: Math.max(height, host.activeLoader ? Math.max(host.activeLoader.height, host.loadedContent ? host.loadedContent.implicitHeight : 0) : 0)
                onContentHeightChanged: contentY = Math.max(0, Math.min(contentY, contentHeight - height))
                boundsBehavior: Flickable.StopAtBounds
                // Nested detail galleries and the Activity/Calendar pages own
                // their own scrolling. The host Flickable must not steal their
                // mouse grabs or cancel hover while the pointer crosses tiles.
                interactive: contentHeight > height && host.hostPageShortcutsEnabled

                // Keep inactive prewarmed pages alive, but remove their zero-opacity
                // items from hit-testing. Qt can still route pointer events into
                // invisible Loader trees when opacity=0 and enabled=false. During
                // a crossfade the incoming page stays above the outgoing one.
                Loader {
                    id: contentLoaderA
                    asynchronous: true
                    readonly property Item contentItem: item as Item
                    width: Math.max(1, Math.min(host.viewportWidth - host.theme.spacing4 * 2, Math.max(600, contentItem ? contentItem.implicitWidth : 600)))
                    height: Math.max(1, contentItem ? contentItem.implicitHeight : 0)
                    transformOrigin: Item.TopLeft
                    x: (contentViewport.width - width) / 2
                    opacity: 0
                    enabled: host.activeSlot === 0
                    visible: host.activeSlot === 0 || opacity > 0.01
                    z: host.activeSlot === 0 ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            // Incoming and outgoing content must remain visible
                            // together while the one shared contour morph runs.
                            duration: host.motion.morph
                            easing.type: host.activeSlot === 0 ? host.motion.enterType : host.motion.exitType
                            easing.bezierCurve: host.activeSlot === 0 ? host.motion.enterCurve : host.motion.exitCurve
                        }
                    }
                    onLoaded: host.onLoaderReady(contentLoaderA)
                }

                Loader {
                    id: contentLoaderB
                    asynchronous: true
                    readonly property Item contentItem: item as Item
                    width: Math.max(1, Math.min(host.viewportWidth - host.theme.spacing4 * 2, Math.max(600, contentItem ? contentItem.implicitWidth : 600)))
                    height: Math.max(1, contentItem ? contentItem.implicitHeight : 0)
                    transformOrigin: Item.TopLeft
                    x: (contentViewport.width - width) / 2
                    opacity: 0
                    enabled: host.activeSlot === 1
                    visible: host.activeSlot === 1 || opacity > 0.01
                    z: host.activeSlot === 1 ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            // Incoming and outgoing content must remain visible
                            // together while the one shared contour morph runs.
                            duration: host.motion.morph
                            easing.type: host.activeSlot === 1 ? host.motion.enterType : host.motion.exitType
                            easing.bezierCurve: host.activeSlot === 1 ? host.motion.enterCurve : host.motion.exitCurve
                        }
                    }
                    onLoaded: host.onLoaderReady(contentLoaderB)
                }

                Loader {
                    id: contentLoaderC
                    asynchronous: true
                    readonly property Item contentItem: item as Item
                    width: Math.max(1, Math.min(host.viewportWidth - host.theme.spacing4 * 2, Math.max(600, contentItem ? contentItem.implicitWidth : 600)))
                    height: Math.max(1, contentItem ? contentItem.implicitHeight : 0)
                    transformOrigin: Item.TopLeft
                    x: (contentViewport.width - width) / 2
                    opacity: 0
                    enabled: host.activeSlot === 2
                    visible: host.activeSlot === 2 || opacity > 0.01
                    z: host.activeSlot === 2 ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            // Incoming and outgoing content must remain visible
                            // together while the one shared contour morph runs.
                            duration: host.motion.morph
                            easing.type: host.activeSlot === 2 ? host.motion.enterType : host.motion.exitType
                            easing.bezierCurve: host.activeSlot === 2 ? host.motion.enterCurve : host.motion.exitCurve
                        }
                    }
                    onLoaded: host.onLoaderReady(contentLoaderC)
                }

                Loader {
                    id: contentLoaderD
                    asynchronous: true
                    readonly property Item contentItem: item as Item
                    width: Math.max(1, Math.min(host.viewportWidth - host.theme.spacing4 * 2, Math.max(600, contentItem ? contentItem.implicitWidth : 600)))
                    height: Math.max(1, contentItem ? contentItem.implicitHeight : 0)
                    transformOrigin: Item.TopLeft
                    x: (contentViewport.width - width) / 2
                    opacity: 0
                    enabled: host.activeSlot === 3
                    visible: host.activeSlot === 3 || opacity > 0.01
                    z: host.activeSlot === 3 ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            // Incoming and outgoing content must remain visible
                            // together while the one shared contour morph runs.
                            duration: host.motion.morph
                            easing.type: host.activeSlot === 3 ? host.motion.enterType : host.motion.exitType
                            easing.bezierCurve: host.activeSlot === 3 ? host.motion.enterCurve : host.motion.exitCurve
                        }
                    }
                    onLoaded: host.onLoaderReady(contentLoaderD)
                }

                Loader {
                    id: contentLoaderE
                    asynchronous: true
                    readonly property Item contentItem: item as Item
                    width: Math.max(1, Math.min(host.viewportWidth - host.theme.spacing4 * 2, Math.max(600, contentItem ? contentItem.implicitWidth : 600)))
                    height: Math.max(1, contentItem ? contentItem.implicitHeight : 0)
                    transformOrigin: Item.TopLeft
                    x: (contentViewport.width - width) / 2
                    opacity: 0
                    enabled: host.activeSlot === 4
                    visible: host.activeSlot === 4 || opacity > 0.01
                    z: host.activeSlot === 4 ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation {
                            // Incoming and outgoing content must remain visible
                            // together while the one shared contour morph runs.
                            duration: host.motion.morph
                            easing.type: host.activeSlot === 4 ? host.motion.enterType : host.motion.exitType
                            easing.bezierCurve: host.activeSlot === 4 ? host.motion.enterCurve : host.motion.exitCurve
                        }
                    }
                    onLoaded: host.onLoaderReady(contentLoaderE)
                }
            }

            Connections {
                target: host.systemContent
                function onHelpScrollRequested(steps: int): void {
                    scopedHelp.scrollHints(steps);
                }
            }

            Connections {
                target: host.mediaContent
                function onHelpScrollRequested(steps: int): void {
                    scopedHelp.scrollHints(steps);
                }
            }

            Item {
                z: 200
                // The scrim follows the complete hub contour in every frame/bar
                // configuration. Header Back/Help remain above it at z:250.
                anchors.fill: parent
                opacity: shellSurface.contentReveal

                WidgetHelp {
                    id: scopedHelp
                    keyboardScroll: true
                    anchors.fill: parent
                    runtime: host.runtime
                    theme: host.theme
                    motion: host.motion
                    open: host.helpVisible
                    title: host.helpCaption
                    bindings: host.helpKeys
                    backdropRadius: host.theme.radiusPanel
                    contentArea: contentViewport
                    onDismissed: {
                        if (host.systemContent)
                            host.systemContent.helpOpen = false;
                        else if (host.mediaContent)
                            host.mediaContent.helpOpen = false;
                        else
                            host.otherHelpOpen = false;
                    }
                }
            }
        }
    }

    LoadingOutline {
        x: shellSurface.x
        y: shellSurface.y
        width: shellSurface.width
        height: shellSurface.height
        surface: shellSurface
        active: !host.frameVisible && host.loadingOperationVisible
        motion: host.motion
        highlightColor: host.loadingOperationColor
    }
}
