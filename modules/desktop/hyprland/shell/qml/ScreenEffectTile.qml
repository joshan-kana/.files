pragma ComponentBehavior: Bound
import QtQuick
import "ScreenEffects.js" as ScreenEffects

QuickSettingChip {
    id: tile
    required property string mode
    required property AppearancePreferences appearance
    readonly property var descriptor: ScreenEffects.descriptor(mode)
    readonly property bool requestedEnabled: appearance.screenEffectsEnabled[mode] === true
    readonly property string effectStatus: appearance.screenEffectStatus(mode)

    icon: descriptor?.glyph || ""
    title: descriptor?.title || ""
    readback: effectStatus
    detailName: title + " effect settings"
    actionId: "SystemContent." + mode + "Toggle"
    detailActionId: "SystemContent." + mode + "Details"
    active: effectStatus === "On"
    checked: requestedEnabled
    switchControl: true
    primaryName: "Toggle " + title
    activeColor: theme.roleColor("reactive")
    onActivated: appearance.setScreenEffect(mode)
}
