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
  LGUI: "LEFTSUPER",
  RGUI: "RIGHTSUPER",
  LSFT: "LEFTSHIFT",
  RSFT: "RIGHTSHIFT",
  LALT: "LEFTALT",
  RALT: "RIGHTALT",
  NO: "",
  TRNS: "",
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
  return shortLegends[code] ?? code;
}

function matches(profile, bindings, filter, layerIndex) {
  const layers = profile?.layers || [];
  const codes = layers[layerIndex]?.codes || {};
  const results = {};
  for (const key of profile?.keys || []) {
    const code = tapCode(codes[key.id]);
    if (!code) continue;
    const found = [];
    for (const binding of bindings || []) {
      const mods = binding.mods || [];
      if (
        (filter === "all" || mods.includes(filter)) &&
        normalize(binding.code) === code
      )
        found.push(binding);
    }
    if (found.length) results[key.id] = found;
  }
  return results;
}
