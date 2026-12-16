pragma ComponentBehavior: Bound
import QtQuick

// Incubate detail content independently of the primary Controls surface.
// Once constructed, keep it alive across navigation and hub close/reopen.
Loader {
    id: detail
    asynchronous: true
    readonly property bool isDeferredDetail: true
    active: false
    required property Motion motion
    property bool requested: false
    readonly property bool exposed: open || requested
    opacity: exposed ? 1 : 0
    visible: exposed || opacity > 0.01
    enabled: exposed
    // Retain the outgoing panel for the crossfade without keeping its
    // controls active or applying an independent translation.
    Binding {
        target: detail.panel
        property: "visible"
        value: detail.visible
        when: !!detail.panel && detail.panel.open !== undefined
    }
    Behavior on opacity {
        NumberAnimation {
            duration: detail.motion.contentFade
            easing.type: detail.exposed ? detail.motion.enterType : detail.motion.exitType
            easing.bezierCurve: detail.exposed ? detail.motion.enterCurve : detail.motion.exitCurve
        }
    }

    readonly property var panel: item
    readonly property bool animatesContentHeight: !!panel && panel.animatesContentHeight === true
    property bool pendingOpen: false
    property var pendingMenuItem: null
    readonly property bool open: panel && panel.open !== undefined ? !!panel.open : pendingOpen
    readonly property string nestedBackLabel: panel?.nestedBackLabel || ""
    readonly property bool operationRunning: !!(panel && panel.operationRunning)
    // Busy panels participate automatically. A panel whose busy state also
    // covers passive reads exposes foregroundBusy to narrow the scope.
    readonly property bool foregroundBusy: !!panel && (panel.foregroundBusy !== undefined ? !!panel.foregroundBusy : !!(panel.busy || panel.operationRunning))
    readonly property bool statusError: !!(panel && panel.statusError)
    readonly property string armedAction: panel && typeof panel.armedAction === "string" ? panel.armedAction : ""
    readonly property string actionShortcutLegend: panel && typeof panel.actionShortcutLegend === "string" ? panel.actionShortcutLegend : ""
    readonly property bool passwordPrompt: !!(panel && panel.passwordPrompt)
    readonly property bool detailView: !!(panel && panel.detailView)
    readonly property bool savedView: !!(panel && panel.savedView)
    readonly property bool profileActionRunning: !!(panel && panel.profileAction && panel.profileAction.running)
    readonly property var pendingNetwork: panel ? panel.pendingNetwork : null
    readonly property string deletePending: panel && panel.deletePending ? panel.deletePending : ""
    readonly property int itemCount: panel && panel.itemCount ? panel.itemCount : 0

    function prewarm(): void {
        active = true;
    }

    function finishLoading(): void {
        active = true;
        // A request during incubation must never reveal an empty detail panel.
        if (!panel && asynchronous)
            asynchronous = false;
    }

    function openView(): void {
        pendingOpen = true;
        if (panel)
            panel.openView();
        else
            finishLoading();
    }

    function closeView(): void {
        pendingOpen = false;
        if (panel)
            panel.closeView();
    }

    function openFor(entry: var): void {
        pendingOpen = true;
        pendingMenuItem = entry;
        if (panel)
            panel.openFor(entry);
        else
            finishLoading();
    }

    function closeMenu(): void {
        pendingOpen = false;
        pendingMenuItem = null;
        if (panel)
            panel.closeMenu();
    }

    function cancelNested(): bool {
        return !!((open || requested) && panel && typeof panel.cancelNested === "function" && panel.cancelNested());
    }

    function invoke(method: string, ...args) {
        // Keyboard input can arrive while this view is still incubating.
        // Finish construction in that case rather than dropping the action.
        if (!panel)
            finishLoading();
        if (panel && typeof panel[method] === "function")
            return panel[method](...args);
        console.warn("Unavailable detail action:", method);
        return undefined;
    }

    onLoaded: {
        // Populate data-backed galleries during incubation, before their
        // first opening morph. Other detail types need no preparation.
        if (panel && typeof panel.prewarm === "function")
            panel.prewarm();
        if (!pendingOpen || !item)
            return;
        if (pendingMenuItem)
            panel.openFor(pendingMenuItem);
        else
            panel.openView();
    }
}
