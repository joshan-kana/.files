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
  BRACKETLEFT: "LEFTBRACE",
  BRACKETRIGHT: "RIGHTBRACE",
  ESC: "ESCAPE",
  PRTSC: "PRINTSCREEN",
  PGDOWN: "PAGEDOWN",
  DELETE: "DELETE",
  CAPS: "CAPSLOCK",
};

function normalize(value) {
  const name = String(value ?? "")
    .toUpperCase()
    .replace(/^KC_/, "");
  if (/^N[0-9]$/.test(name)) return name[1];
  return symbols[name] ?? names[name] ?? name;
}

function tapCode(raw) {
  if (
    typeof raw !== "string" ||
    !raw ||
    ["KC_NO", "KC_TRNS", "KC_TRANSPARENT", "_______"].includes(raw)
  )
    return "";
  const simple = raw.match(/^KC_([A-Z0-9_]+)$/);
  if (simple) return normalize(simple[1]);
  const wrapped = raw.match(
    /^(?:LT|MT|LCTL_T|RCTL_T|LSFT_T|RSFT_T|LALT_T|RALT_T|LGUI_T|RGUI_T|LSFT|RSFT|LCTL|RCTL|LALT|RALT|LGUI|RGUI|LCAG|MEH)\(.*?(KC_[A-Z0-9_]+)\)$/,
  );
  if (wrapped) return tapCode(wrapped[1]);
  // keymap-drawer emits semantic ZMK tap labels rather than QMK keycodes.
  if (symbols[raw] !== undefined) return normalize(raw);
  if (
    /^[A-Za-z0-9_]+$/.test(raw) &&
    !/^(MO|TO|TG|DF|OSL|TT|RGB|MAC_|ORYX_|QK_)/.test(raw)
  )
    return normalize(raw);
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
  // This is a preview of the selected layer over Base, not a live firmware state.
  for (const index of layerIndex > 0 ? [layerIndex, 0] : [0]) {
    const layer = layers[index];
    if (!layer) continue;
    const code = layer.codes?.[keyId] || "";
    const tap = layer.taps?.[keyId] || null;
    const hold = layer.holds?.[keyId] || holdForCode(code);
    if (
      tap?.macro ||
      hold ||
      tap ||
      (code && !["KC_TRNS", "KC_TRANSPARENT", "_______"].includes(code))
    )
      return { code, tap, hold, layer: index };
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
  VOLD: "Volume −",
  VOLU: "Volume +",
  RGB_VAD: "RGB −",
  RGB_VAI: "RGB +",
};

function legend(raw) {
  if (shortLegends[raw]) return shortLegends[raw];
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

function modifiers(values) {
  const names = {
    leftAlt: "alt",
    rightAlt: "alt",
    leftCtrl: "ctrl",
    rightCtrl: "ctrl",
    leftGui: "super",
    rightGui: "super",
    leftShift: "shift",
    rightShift: "shift",
  };
  return Object.keys(values || {})
    .filter((key) => values[key] && names[key])
    .map((key) => names[key]);
}

function bindingModifiers(mods) {
  const names = new Set();
  for (const mod of mods || []) {
    if (mod === "meh") {
      names.add("ctrl");
      names.add("alt");
      names.add("shift");
    } else {
      names.add(mod === "main" ? "super" : mod);
    }
  }
  return [...names].sort();
}

function fixedModifiers(assignment) {
  if (assignment.tap?.modifiers) {
    const explicit = [...new Set(modifiers(assignment.tap.modifiers))].sort();
    if (explicit.length) return explicit;
  }
  const match = assignment.code.match(
    /^(LSFT|RSFT|LCTL|RCTL|LALT|RALT|LGUI|RGUI|LCAG|MEH)\(KC_/,
  );
  if (!match) return null;
  const names = {
    LSFT: ["shift"],
    RSFT: ["shift"],
    LCTL: ["ctrl"],
    RCTL: ["ctrl"],
    LALT: ["alt"],
    RALT: ["alt"],
    LGUI: ["super"],
    RGUI: ["super"],
    LCAG: ["ctrl", "alt", "super"],
    MEH: ["ctrl", "alt", "shift"],
  };
  return names[match[1]].slice().sort();
}

// The same shortcut-query interpretation is used by both views, the key
// highlights, and cross-layer lookup.
function queryMatches(binding, query) {
  const term = String(query || "")
    .trim()
    .toLowerCase();
  if (!term) return true;
  const compact = term.replace(/\s+/g, "");
  return [binding.key, binding.description, binding.section].some((value) => {
    const text = String(value || "").toLowerCase();
    return (
      text.includes(term) ||
      (term.includes("+") && text.replace(/\s+/g, "").includes(compact))
    );
  });
}

function allowsMods(mods, filter) {
  if (filter === "meh")
    return ["ctrl", "alt", "shift"].every((mod) => mods.includes(mod));
  return (
    filter === "all" || mods.includes(filter === "main" ? "super" : filter)
  );
}

function matches(profile, bindings, filter, layerIndex) {
  if (!(profile?.layers || []).length) return {};
  const byCode = {};
  for (const binding of bindings || []) {
    if (!allowsMods(bindingModifiers(binding.mods), filter)) continue;
    const code = normalize(binding.code);
    if (!byCode[code]) byCode[code] = [];
    byCode[code].push(binding);
  }
  const results = {};
  for (const key of profile.keys || []) {
    const assignment = effectiveKey(profile, layerIndex, key.id);
    if (assignment.tap?.macro) continue;
    const code = tapCode(assignment.code);
    if (!code) continue;
    const fixed = fixedModifiers(assignment);
    const found = (byCode[code] || []).filter((binding) => {
      if (!fixed) return true;
      const mods = bindingModifiers(binding.mods);
      return (
        mods.length === fixed.length && mods.every((mod, i) => mod === fixed[i])
      );
    });
    if (found.length) results[key.id] = found;
  }
  return results;
}

// Prepare expensive desktop-to-physical matching only when the profile or
// shortcut registry changes. Typing a query merely filters these assignments.
function buildIndex(profile, bindings) {
  const desktop = new Map();
  const firmware = [];
  const keyNames = {};
  for (const key of profile?.keys || []) keyNames[key.id] = key.label || key.id;
  for (let index = 0; index < (profile?.layers || []).length; ++index) {
    const layer = profile.layers[index];
    const found = matches(profile, bindings, "all", index);
    for (const [id, assignments] of Object.entries(found)) {
      const effective = effectiveKey(profile, index, id);
      for (const binding of assignments) {
        const identity = [
          id,
          effective.layer,
          binding.key,
          binding.description,
        ].join("|");
        if (!desktop.has(identity)) {
          const origin = profile.layers[effective.layer];
          desktop.set(identity, {
            kind: "desktop",
            key: binding.key,
            description: binding.description,
            section: binding.section,
            mods: bindingModifiers(binding.mods),
            physicalId: id,
            layer: effective.layer,
            keyLabel:
              origin?.labels?.[id] || legend(effective.code) || keyNames[id],
            availableLayers: [],
          });
        }
        const result = desktop.get(identity);
        if (
          index !== effective.layer &&
          !result.availableLayers.includes(index)
        )
          result.availableLayers.push(index);
      }
    }
    for (const key of profile.keys || []) {
      const id = key.id;
      const code = layer.codes?.[id] || "";
      const tap = layer.taps?.[id];
      const hold = layer.holds?.[id] || holdForCode(code);
      const label = layer.labels?.[id] || "";
      const description =
        tapDescription(tap) || legend(code) || holdDescription(hold);
      if (!label && !tap && !hold && !tapCode(code)) continue;
      firmware.push({
        kind: "firmware",
        key: label || description || key.label || id,
        description:
          label && description && description !== label
            ? description
            : "Firmware assignment",
        searchable: [label, description, holdDescription(hold), code]
          .join(" ")
          .toLowerCase(),
        physicalId: id,
        layer: index,
        keyLabel: label || legend(code) || key.label || id,
        availableLayers: [],
      });
    }
  }
  for (const [index, encoder] of (profile?.encoders || []).entries()) {
    for (const [layer, actions] of (encoder.layers || []).entries()) {
      for (const [direction, code] of [
        ["ccw", actions.ccw],
        ["cw", actions.cw],
      ]) {
        const name =
          "Encoder" + (profile.encoders.length > 1 ? " " + (index + 1) : "");
        const motion = direction === "ccw" ? "Counterclockwise" : "Clockwise";
        firmware.push({
          kind: "encoder",
          key: legend(code) || code,
          description: name + " · " + motion,
          searchable: [
            name,
            "knob",
            "encoder",
            motion,
            direction,
            code,
            legend(code),
          ]
            .join(" ")
            .toLowerCase(),
          physicalId: "",
          layer,
          keyLabel: name + " " + motion,
          availableLayers: [],
        });
      }
    }
  }
  return { desktop: [...desktop.values()], firmware };
}

function search(index, query, filter) {
  const term = String(query || "")
    .trim()
    .toLowerCase();
  if (!term) return [];
  const results = [];
  const occupied = new Set();
  for (const item of index?.desktop || []) {
    if (!queryMatches(item, term) || !allowsMods(item.mods, filter)) continue;
    results.push(item);
    occupied.add([item.layer, item.physicalId].join(":"));
  }
  for (const item of index?.firmware || []) {
    if (
      !item.searchable.includes(term) ||
      (item.kind === "firmware" &&
        occupied.has([item.layer, item.physicalId].join(":")))
    )
      continue;
    results.push(item);
  }
  return results.sort(
    (a, b) =>
      (a.kind !== "desktop") - (b.kind !== "desktop") ||
      a.layer - b.layer ||
      a.key.localeCompare(b.key),
  );
}
