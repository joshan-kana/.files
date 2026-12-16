pragma ComponentBehavior: Bound
import QtQuick

// A palette destination provides data and operations, while the palette owns
// search input, selection, contextual actions, surface geometry, and focus.
// Independent QML import contexts pass shared shell objects structurally.
Item {
    property var runtime: null
    property var theme: null
    property var motion: null
    property string backend: ""
    property string title: ""
    property string placeholder: "Search…"
    property string emptyMessage: "NO MATCHES"
    property string primaryLabel: "OPEN"
    property int minimumHeight: 350
    property int maximumHeight: 810
    property string query: ""
    property var entries: []
    property var selectedEntry: null
    property bool detailsOpen: false
    property int detailsMinimumHeight: 620
    property bool hideSearchInDetails: false
    property var detailData: null
    property Component detailsComponent: null
    property string detailSource: ""
    property var detailsHelpBindings: []
    property string detailSelectionLabel: ""
    property bool detailAdjustable: false
    property bool detailPaging: false
    function closeDetails(): void {
        detailsOpen = false;
        detailData = null;
        detailSource = "";
    }
    property Component previewComponent: null
    property bool previewVisible: false
    property var toolbarActions: []
    property int toolbarHeight: 0
    signal toolbarAction(string action)
    property string feedback: ""
    signal activated(var entry, bool keepOpen)
    signal actionExecuted(var entry, string action, bool keepOpen)
    signal actionsChanged
    signal closeRequested
    signal promptRequested(var prompt)
    signal promptDismissed(int promptId)
    function respondToPrompt(promptId: int, value: string, cancelled: bool): void {
    }
    function actionsFor(entry) {
        return [];
    }
    function activateMissing(): void {
    }
    function openCommand(action: string): bool {
        return false;
    }
    function entered() {
    }
    function leaving() {
    }
    function suspend() {
    }
    function resume() {
    }
}
