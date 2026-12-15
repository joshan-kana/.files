pragma ComponentBehavior: Bound
import QtQuick
import "ScreenEffects.js" as ScreenEffects

QuickSettingChip {
    id: tile
    required property string mode
    required property AppearancePreferences appearance
    readonly property var descriptor: ScreenEffects.descriptor(mode)
    readonly property bool requestedEnabled: appearance.screenEffectsEnabled[mode] === true
    readonly property bool nativeEffect: appearance.isScreenFx(mode)
    readonly property bool effectSuspended: appearance.screenEffectsSuspended || (nativeEffect && !appearance.spatialMotionEnabled)

    icon: descriptor?.glyph || ""
    title: descriptor?.title || ""
    readback: !requestedEnabled ? "Off" : effectSuspended ? "Suspended" : nativeEffect && !appearance.screenFxAvailable ? "Unavailable" : "On"
    detailName: title + " effect settings"
    actionId: "SystemContent." + mode + "Toggle"
    detailActionId: "SystemContent." + mode + "Details"
    active: requestedEnabled && !effectSuspended && (!nativeEffect || appearance.screenFxAvailable)
    checked: requestedEnabled
    switchControl: true
    primaryName: "Toggle " + title
    activeColor: theme.roleColor("reactive")
    onActivated: appearance.setScreenEffect(mode)
}
