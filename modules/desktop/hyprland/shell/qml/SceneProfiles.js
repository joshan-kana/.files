// Scenes capture current visual preferences and restore them as one selection.
const booleanAppearanceKeys = [
  "wallpaperSpectrumEnabled",
  "musicReactiveEnabled",
  "windowTransparencyEnabled",
  "shellGlassEnabled",
  "frameVisible",
  "blurEnabled",
  "atmosphereEnabled",
  "atmosphereAudioEnabled",
  "atmosphereBackdrop",
  "islandVisualizerEnabled",
  "controlsVisualizerEnabled",
  "mediaVisualizerEnabled",
  "wallpaperLyricsEnabled",
];
const appearanceKeys = [
  ...booleanAppearanceKeys,
  "atmosphereMode",
  "screenEffectsEnabled",
];

function validProfile(profile, effectKeys) {
  const appearance = profile?.appearance;
  const enabled = appearance?.screenEffectsEnabled;
  return !!(
    profile &&
    typeof profile.name === "string" &&
    profile.name.trim() === profile.name &&
    profile.name.length > 0 &&
    profile.name.length <= 40 &&
    appearance &&
    Object.keys(appearance).length === appearanceKeys.length &&
    booleanAppearanceKeys.every(
      (key) => typeof appearance[key] === "boolean",
    ) &&
    typeof appearance.atmosphereMode === "string" &&
    enabled &&
    typeof enabled === "object" &&
    !Array.isArray(enabled) &&
    Array.isArray(effectKeys) &&
    Object.keys(enabled).length === effectKeys.length &&
    effectKeys.every((key) => typeof enabled[key] === "boolean") &&
    typeof profile.animations === "boolean" &&
    typeof profile.silent === "boolean" &&
    typeof profile.presentation === "boolean"
  );
}

function cleanProfiles(items, effectKeys) {
  if (!Array.isArray(items)) return [];
  const names = new Set();
  return items
    .filter((profile) => {
      if (!validProfile(profile, effectKeys) || names.has(profile.name))
        return false;
      names.add(profile.name);
      return true;
    })
    .slice(0, 12);
}

function validLibrary(value, effectKeys) {
  return (
    value !== null &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Array.isArray(value.items) &&
    value.items.length <= 12 &&
    cleanProfiles(value.items, effectKeys).length === value.items.length
  );
}

function appearanceValues(profile) {
  return Object.assign({}, profile.appearance);
}
