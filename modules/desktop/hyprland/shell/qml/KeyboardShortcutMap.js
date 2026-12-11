// Only tap outputs that can be identified unambiguously are mapped to shortcuts.
// Unknown firmware behaviours deliberately remain unhighlighted.
const names = {
  GRV: "GRAVE",
  MINS: "MINUS",
  EQL: "EQUAL",
  LBRC: "LEFTBRACE",
  RBRC: "RIGHTBRACE",
  BSLS: "BACKSLASH",
  SCLN: "SEMICOLON",
  QUOT: "APOSTROPHE",
  COMM: "COMMA",
  DOT: "PERIOD",
  SLSH: "SLASH",
  ESC: "ESCAPE",
  ESCAPE: "ESCAPE",
  BSPC: "BACKSPACE",
  ENT: "ENTER",
  SPC: "SPACE",
  DEL: "DELETE",
  INS: "INSERT",
  PGUP: "PAGEUP",
  PGDN: "PAGEDOWN",
  RGHT: "RIGHT",
  LEFT: "LEFT",
  UP: "UP",
  DOWN: "DOWN",
  QUOTE: "APOSTROPHE",
  DQUO: "APOSTROPHE",
  LGUI: "LEFTSUPER",
  RGUI: "RIGHTSUPER",
  LSHIFT: "LEFTSHIFT",
  RSHIFT: "RIGHTSHIFT",
  LCTRL: "LEFTCTRL",
  RCTRL: "RIGHTCTRL",
  LEFT_GUI: "LEFTSUPER",
  RIGHT_GUI: "RIGHTSUPER",
  LEFT_CTRL: "LEFTCTRL",
  RIGHT_CTRL: "RIGHTCTRL",
  LEFT_SHIFT: "LEFTSHIFT",
  RIGHT_SHIFT: "RIGHTSHIFT",
  LEFT_ALT: "LEFTALT",
  RIGHT_ALT: "RIGHTALT",
  LCTL: "LEFTCTRL",
  RCTL: "RIGHTCTRL",
  LSFT: "LEFTSHIFT",
  RSFT: "RIGHTSHIFT",
  LALT: "LEFTALT",
  RALT: "RIGHTALT",
  TRNS: "",
  NO: "",
};

const symbols = {
  COMMA: "COMMA",
  PERIOD: "PERIOD",
  SLASH: "SLASH",
  SEMICOLON: "SEMICOLON",
  APOSTROPHE: "APOSTROPHE",
  MINUS: "MINUS",
  EQUAL: "EQUAL",
  LEFTBRACE: "LEFTBRACE",
  RIGHTBRACE: "RIGHTBRACE",
  BACKSLASH: "BACKSLASH",
  ",": "COMMA",
  ".": "PERIOD",
  "/": "SLASH",
  ";": "SEMICOLON",
  "'": "APOSTROPHE",
  "-": "MINUS",
  "=": "EQUAL",
  "[": "LEFTBRACE",
  "]": "RIGHTBRACE",
  "\\": "BACKSLASH",
  SPACE: "SPACE",
  RETURN: "ENTER",
  TAB: "TAB",
  ESC: "ESCAPE",
  PRTSC: "PRINTSCREEN",
  PGDOWN: "PAGEDOWN",
  DELETE: "DELETE",
  CAPS: "CAPSLOCK",
};

function normalize(value) {
  const name = String(value ?? "").toUpperCase();
  return symbols[name] ?? names[name] ?? name;
}

function tapCode(raw) {
  if (typeof raw !== "string") return "";
  const simple = raw.toUpperCase().match(/^KC_([A-Z0-9_]+)$/);
  if (simple) return normalize(simple[1]);
  // QMK layer-taps and mod-taps expose an ordinary tap key. Hold/combos
  // are not inferred to be active just because the key can produce a tap.
  if (
    /^(?:LT|MT|LCTL_T|RCTL_T|LSFT_T|RSFT_T|LALT_T|RALT_T|LGUI_T|RGUI_T)\(/.test(
      raw,
    )
  ) {
    const tap = raw.match(/KC_([A-Z0-9_]+)\)$/);
    return tap ? normalize(tap[1]) : "";
  }
  return "";
}

function holdForCode(code) {
  if (typeof code !== "string") return null;
  const layerTap = code.match(/^LT\((\d+),\s*KC_[A-Z0-9_]+\)$/);
  if (layerTap) return { code: "MO", layer: Number(layerTap[1]) };
  const modTap = code.match(/^MT\(([^,]+),\s*KC_[A-Z0-9_]+\)$/);
  if (modTap) {
    const mods = [
      ...new Set(
        modTap[1]
          .split("|")
          .map(
            (value) =>
              ({
                MOD_LCTL: "Ctrl",
                MOD_RCTL: "Ctrl",
                MOD_LALT: "Alt",
                MOD_RALT: "Alt",
                MOD_LGUI: "Super",
                MOD_RGUI: "Super",
                MOD_LSFT: "Shift",
                MOD_RSFT: "Shift",
              })[value.trim()],
          )
          .filter(Boolean),
      ),
    ];
    return { description: mods.join(" + ") };
  }
  const singleMod = code.match(
    /^(LCTL|RCTL|LALT|RALT|LGUI|RGUI|LSFT|RSFT)_T\(KC_[A-Z0-9_]+\)$/,
  );
  if (singleMod)
    return {
      description: {
        LCTL: "Ctrl",
        RCTL: "Ctrl",
        LALT: "Alt",
        RALT: "Alt",
        LGUI: "Super",
        RGUI: "Super",
        LSFT: "Shift",
        RSFT: "Shift",
      }[singleMod[1]],
    };
  return null;
}

function effectiveKey(profile, layerIndex, keyId) {
  const layers = profile?.layers || [];
  for (
    let index = Math.min(layerIndex, layers.length - 1);
    index >= 0;
    index--
  ) {
    const layer = layers[index];
    const code = layer.codes?.[keyId];
    const hold = layer.holds?.[keyId] || holdForCode(code);
    const tap = layer.taps?.[keyId] || null;
    if (
      hold ||
      tap ||
      (code !== undefined &&
        code !== null &&
        !["KC_TRNS", "KC_TRANSPARENT", "_______"].includes(code))
    )
      return { code: code || "", tap, hold, layer: index };
  }
  return { code: "", tap: null, hold: null, layer: -1 };
}

function tapDescription(tap) {
  if (!tap) return "";
  if (tap.layer !== undefined) {
    const kind =
      {
        TG: "Toggle",
        TO: "Switch to",
        MO: "Hold layer",
        OSL: "One-shot layer",
      }[tap.code] || tap.code;
    return [kind, tap.layer].join(" ");
  }
  return tap.description || "";
}

function holdDescription(hold) {
  if (!hold) return "";
  if (hold.code === "MO" && hold.layer !== undefined)
    return `Layer ${hold.layer}`;
  const modifiers = hold.modifiers || {};
  const active = Object.keys(modifiers)
    .filter((key) => modifiers[key])
    .map(
      (key) =>
        ({
          leftAlt: "Alt",
          leftCtrl: "Ctrl",
          leftGui: "Super",
          leftShift: "Shift",
          rightAlt: "Alt",
          rightCtrl: "Ctrl",
          rightGui: "Super",
          rightShift: "Shift",
        })[key] || key,
    );
  const code = hold.code
    ? legend(
        hold.code.startsWith("KC_") ? hold.code : ["KC_", hold.code].join(""),
      )
    : "";
  return [...active, code, !active.length && !code ? hold.description : ""]
    .filter(Boolean)
    .join(" + ");
}

const shortLegends = {
  LEFTSUPER: "Super",
  RIGHTSUPER: "Super",
  LEFTALT: "Alt",
  RIGHTALT: "Alt",
  LEFTCTRL: "Ctrl",
  RIGHTCTRL: "Ctrl",
  LEFTSHIFT: "Shift",
  RIGHTSHIFT: "Shift",
  ESCAPE: "Esc",
  BACKSPACE: "⌫",
  DELETE: "Del",
  CAPSLOCK: "Caps",
  ENTER: "Enter",
  SPACE: "Space",
  PRINTSCREEN: "PrtSc",
  PAGEUP: "PgUp",
  PAGEDOWN: "PgDn",
  SCROLLLOCK: "Scroll",
  LEFTBRACE: "[",
  RIGHTBRACE: "]",
  BACKSLASH: "\\",
  APOSTROPHE: "'",
  SEMICOLON: ";",
  COMMA: ",",
  PERIOD: ".",
  SLASH: "/",
  MINUS: "-",
  EQUAL: "=",
  GRAVE: "`",
  MS_BTN1: "Mouse1",
  MS_BTN2: "Mouse2",
  MS_BTN3: "Mouse3",
};

function legend(raw) {
  const code = tapCode(raw);
  if (code) return shortLegends[code] ?? code;
  if (
    typeof raw === "string" &&
    raw &&
    !["KC_NO", "KC_TRNS", "KC_TRANSPARENT", "TG", "TO", "MO", "OSL"].includes(
      raw,
    )
  )
    return raw.replace(/^KC_/, "");
  return "";
}

function matches(profile, bindings, filter, layerIndex) {
  const layers = profile?.layers || [];
  if (!layers.length) return {};

  const results = {};
  for (const key of profile?.keys || []) {
    const code = tapCode(effectiveKey(profile, layerIndex, key.id).code);
    if (!code) continue;
    const found = [];
    for (const binding of bindings || []) {
      const mods = binding.mods || [];
      if (
        (filter === "all" ||
          mods.includes(filter) ||
          (filter === "main" && mods.includes("super"))) &&
        normalize(binding.code) === code
      )
        found.push(binding);
    }
    if (found.length) results[key.id] = found;
  }
  return results;
}
