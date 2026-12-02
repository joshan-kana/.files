// Scenes contain user-selected shell modes and switches. Schedules, hardware,
// application state and other persistent preferences remain with their owners.
const appearanceKeys = [
  "wallpaperSpectrumEnabled",
  "musicReactiveEnabled",
  "windowTransparencyEnabled",
  "shellGlassEnabled",
  "frameVisible",
  "blurEnabled",
];

const optionalAppearanceKeys = [
  "atmosphereEnabled",
  "atmosphereAudioEnabled",
  "atmosphereBackdrop",
  "islandVisualizerEnabled",
  "controlsVisualizerEnabled",
  "mediaVisualizerEnabled",
  "wallpaperLyricsEnabled",
];
const requiredAppearanceKeys = [...appearanceKeys];
const optionalModeKeys = ["atmosphereMode"];
const effectKeys = ["vhs", "crt", "glitch", "monochrome"];
function supportedEffects(values) {
  const result = {};
  for (const key of effectKeys) result[key] = values[key];
  return result;
}
appearanceKeys.push(
  ...optionalAppearanceKeys,
  ...optionalModeKeys,
  "screenEffectsEnabled",
);

function validProfile(profile) {
  return !!(
    profile &&
    typeof profile.name === "string" &&
    profile.name.trim() === profile.name &&
    profile.name.length > 0 &&
    profile.name.length <= 40 &&
    profile.appearance &&
    requiredAppearanceKeys.every(
      (key) => typeof profile.appearance[key] === "boolean",
    ) &&
    optionalAppearanceKeys.every(
      (key) =>
        !(key in profile.appearance) ||
        typeof profile.appearance[key] === "boolean",
    ) &&
    optionalModeKeys.every(
      (key) =>
        !(key in profile.appearance) ||
        typeof profile.appearance[key] === "string",
    ) &&
    (profile.appearance.screenEffectsEnabled === undefined ||
      (profile.appearance.screenEffectsEnabled !== null &&
        effectKeys.every(
          (key) =>
            typeof profile.appearance.screenEffectsEnabled[key] === "boolean",
        ) &&
        Object.values(profile.appearance.screenEffectsEnabled).every(
          (value) => typeof value === "boolean",
        ))) &&
    typeof profile.animations === "boolean" &&
    typeof profile.silent === "boolean" &&
    typeof profile.presentation === "boolean"
  );
}

function cleanProfiles(items) {
  if (!Array.isArray(items)) return [];
  const names = new Set();
  return items
    .filter((profile) => {
      if (!validProfile(profile) || names.has(profile.name)) return false;
      names.add(profile.name);
      return true;
    })
    .slice(0, 12)
    .map((profile) => {
      const appearance = Object.assign({}, profile.appearance);
      if (appearance.screenEffectsEnabled)
        appearance.screenEffectsEnabled = supportedEffects(
          appearance.screenEffectsEnabled,
        );
      return Object.assign({}, profile, { appearance });
    });
}

function validLibrary(value) {
  return (
    value !== null &&
    typeof value === "object" &&
    !Array.isArray(value) &&
    Array.isArray(value.items) &&
    value.items.length <= 12 &&
    cleanProfiles(value.items).length === value.items.length
  );
}

function appearanceValues(profile) {
  const values = {};
  for (const key of [...requiredAppearanceKeys, ...optionalAppearanceKeys])
    if (typeof profile.appearance[key] === "boolean")
      values[key] = profile.appearance[key];
  for (const key of optionalModeKeys)
    if (typeof profile.appearance[key] === "string")
      values[key] = profile.appearance[key];
  if (profile.appearance.screenEffectsEnabled)
    values.screenEffectsEnabled = supportedEffects(
      profile.appearance.screenEffectsEnabled,
    );
  return values;
}
