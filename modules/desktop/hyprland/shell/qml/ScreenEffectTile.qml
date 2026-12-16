pragma ComponentBehavior: Bound
import QtQuick
import "ScreenEffects.js" as ScreenEffects

QuickSettingChip {
    id: tile
    required property string mode
    required property AppearancePreferences appearance
    readonly property var descriptor: ScreenEffects.descriptor(mode)

    icon: descriptor?.glyph || ""
    title: descriptor?.title || ""
    readback: appearance.screenEffectsSuspended ? "Suspended" : active ? "On" : "Off"
    detailName: title + " effect settings"
    actionId: "SystemContent." + mode + "Toggle"
    detailActionId: "SystemContent." + mode + "Details"
    active: appearance.screenEffectEnabled(mode)
    checked: appearance.screenEffectsEnabled[mode] === true
    switchControl: true
    primaryName: "Toggle " + title
    activeColor: theme.roleColor("reactive")
    onActivated: appearance.setScreenEffect(mode)
}
