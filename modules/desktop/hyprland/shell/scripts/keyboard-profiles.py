#!/usr/bin/env python3
"""Install user-owned keyboard profiles, using keymap-drawer for QMK/ZMK parsing."""

import argparse
import io
import json
import math
import os
import re
import sys
from pathlib import Path

import json5
from keymap_drawer.config import Config
from keymap_drawer.parse import QmkJsonParser, ZmkKeymapParser
from keymap_drawer.physical_layout import PhysicalLayoutGenerator, _parse_dts_layout


class ZmkSourceParser(ZmkKeymapParser):
    """Retain upstream-preprocessed bindings, which distinguish actions from tap labels."""

    def _get_layers(self, dts):
        parents = dts.get_compatible_nodes("zmk,keymap")
        nodes = [node for parent in parents for node in parent.children if node.get_string("status") != "reserved"]
        self.raw_bindings = [node.get_phandle_array("bindings") or [] for node in nodes]
        return super()._get_layers(dts)


def geometry(path, layout_name=None):
    """Convert keymap-drawer physical positions into the shell's key units."""
    config = Config()
    if path.suffix.lower() in (".dts", ".dtsi", ".overlay"):
        layouts = _parse_dts_layout(path, config.parse_config)
        names = list(layouts.layouts)
        if not layout_name and len(names) != 1:
            raise ValueError("select a layout with --layout: " + ", ".join(names))
        if layout_name and layout_name not in names:
            raise ValueError(f"unknown layout {layout_name!r}; available: {', '.join(names)}")
        layout = layouts.generate(layout_name=layout_name, key_size=config.draw_config.key_h)
        source = [{} for _ in layout.keys]
    else:
        info = json5.loads(path.read_text())
        names = list(info.get("layouts", {}))
        if not layout_name:
            if len(names) != 1:
                raise ValueError("select a layout with --layout: " + ", ".join(names))
            layout_name = names[0]
        canonical = info.get("layout_aliases", {}).get(layout_name, layout_name)
        if canonical not in names:
            raise ValueError(f"unknown layout {layout_name!r}; available: {', '.join(names)}")
        source = info["layouts"][canonical]["layout"]
        layout = PhysicalLayoutGenerator(
            config=config,
            qmk_info_json=io.BytesIO(json.dumps(info).encode()),
            layout_name=layout_name,
        ).generate()
    if len(layout.keys) != len(source):
        raise ValueError("physical layout and key order differ")
    size = config.draw_config.key_h
    keys = []
    for i, (key, raw) in enumerate(zip(layout.keys, source, strict=True)):
        matrix = raw.get("matrix")
        ident = f"m{matrix[0]}-{matrix[1]}" if matrix else f"k{i}"
        item = {
            "id": ident,
            "x": round((key.pos.x - key.width / 2) / size, 4),
            "y": round((key.pos.y - key.height / 2) / size, 4),
            "w": round(key.width / size, 4),
            "h": round(key.height / size, 4),
            "angle": key.rotation,
        }
        if matrix:
            item["matrix"] = matrix
        if raw.get("label"):
            item["label"] = raw["label"]
        keys.append(item)
    return keys


def firmware_layers(path, keys):
    """Adapt saved firmware exports to keymap-drawer's parsing interfaces."""
    if path.suffix == ".keymap":
        parser = ZmkSourceParser(Config().parse_config, None)
        with path.open() as stream:
            parsed = parser.parse(stream)
        result = []
        for (name, entries), raw_bindings in zip(parsed["layers"].items(), parser.raw_bindings, strict=True):
            if len(entries) != len(keys) or len(raw_bindings) != len(keys):
                raise ValueError(f"ZMK layer {name}: unexpected key count")
            codes, labels, taps, holds = {}, {}, {}, {}
            for key, entry, raw in zip(keys, entries, raw_bindings, strict=True):
                spec = {"t": entry} if isinstance(entry, str) else entry
                tap = spec.get("t", spec.get("tap", ""))
                hold = spec.get("h", spec.get("hold", ""))
                action = raw.split(maxsplit=1)[0]
                # Display legends from keymap-drawer are not necessarily HID outputs.
                if action == "&trans":
                    code = "KC_TRNS"
                elif action in ("&kp", "&mt", "&lt"):
                    code = tap
                else:
                    code = "KC_NO"
                codes[key["id"]] = code
                if action in ("&mo", "&to", "&tog", "&sl"):
                    kind = {"&mo": "MO", "&to": "TO", "&tog": "TG", "&sl": "OSL"}[action]
                    target = raw.split(maxsplit=1)[1] if " " in raw else ""
                    if target.isdecimal():
                        taps[key["id"]] = {"code": kind, "layer": int(target)}
                    else:
                        taps[key["id"]] = {"description": hold or tap or action}
                elif tap and action not in ("&none", "&trans"):
                    labels[key["id"]] = tap
                if hold and action in ("&kp", "&mt", "&lt"):
                    holds[key["id"]] = {"description": hold}
            result.append({"name": name, "codes": codes, "labels": labels, "taps": taps, "holds": holds})
        return result, {"combos": parsed.get("combos", [])}

    data = json5.loads(path.read_text())
    if isinstance(data.get("layout"), dict) and "revision" in data["layout"]:
        layers = data["layout"]["revision"]["layers"]
        result = []
        for index, layer in enumerate(layers):
            if len(layer["keys"]) != len(keys):
                raise ValueError(f"Oryx layer {index} has {len(layer['keys'])} keys; expected {len(keys)}")
            codes, labels, taps, holds = {}, {}, {}, {}
            for key, entry in zip(keys, layer["keys"], strict=True):
                tap, hold = entry.get("tap") or {}, entry.get("hold") or {}
                code = tap.get("code")
                if code:
                    codes[key["id"]] = code
                    if any(tap.get(name) is not None for name in ("layer", "modifiers", "description", "macro")):
                        taps[key["id"]] = {
                            field: tap[field]
                            for field in ("code", "layer", "modifiers", "description", "macro")
                            if tap.get(field) is not None
                        }
                if hold.get("code"):
                    holds[key["id"]] = {
                        field: hold[field] for field in ("code", "layer", "modifiers", "description") if hold.get(field) is not None
                    }
                if entry.get("customLabel"):
                    labels[key["id"]] = entry["customLabel"]
            result.append({"name": layer.get("title") or f"Layer {index}", "codes": codes, "labels": labels, "taps": taps, "holds": holds})
        return result, {}

    layers = data.get("layers", data.get("layout"))
    if not isinstance(layers, list):
        raise ValueError("expected QMK, VIA or Vial JSON layers")
    matrix_keys = [key for key in keys if "matrix" in key]
    rows = 1 + max((key["matrix"][0] for key in matrix_keys), default=-1)
    columns = 1 + max((key["matrix"][1] for key in matrix_keys), default=-1)
    visual = []
    for index, layer in enumerate(layers):
        if not isinstance(layer, list):
            raise ValueError(f"layer {index} is not a key list")
        if layer and isinstance(layer[0], list):
            if not matrix_keys:
                raise ValueError("matrix layers require matrix-labelled geometry")
            codes = [layer[key["matrix"][0]][key["matrix"][1]] for key in keys]
        elif len(layer) == rows * columns and matrix_keys and not isinstance(data.get("layout"), str):
            codes = [layer[key["matrix"][0] * columns + key["matrix"][1]] for key in keys]
        elif len(layer) == len(keys):
            codes = layer  # QMK Configurator layers use physical order. VIA uses matrix order.
        else:
            raise ValueError(f"layer {index}: {len(layer)} codes cannot map to {len(keys)} physical keys")
        visual.append(["KC_NO" if code == -1 else str(code) for code in codes])

    buffer = io.StringIO(json.dumps({"layers": visual}))
    buffer.name = "keyboard.json"
    maximum_layer = max(
        (int(match.group(1)) for layer in visual for code in layer if (match := re.match(r"(?:MO|TG|TO|DF|TT|OSL|LT)\((\d+)", code))),
        default=-1,
    )
    virtual = [f"L{index}" for index in range(len(visual), maximum_layer + 1)]
    parsed = QmkJsonParser(Config().parse_config, None, virtual_layers=virtual).parse(buffer)
    result = []
    for index, (name, entries) in enumerate(parsed["layers"].items()):
        if index >= len(visual):
            break
        raw = visual[index]
        result.append(
            {
                "name": name,
                "codes": {key["id"]: code for key, code in zip(keys, raw, strict=True)},
                "labels": {
                    key["id"]: (entry if isinstance(entry, str) else entry.get("tap", ""))
                    for key, entry in zip(keys, entries, strict=True)
                    if (entry if isinstance(entry, str) else entry.get("tap", ""))
                },
            }
        )
    # Vial sometimes includes matrix placeholders at precisely duplicated positions.
    disabled = {key["id"] for key in keys if all(layer["codes"][key["id"]] == "KC_NO" for layer in result)}

    def overlap(a, b):
        return all(abs(a[field] - b[field]) < 0.0001 for field in ("x", "y", "w", "h", "angle"))

    omit = {
        key["id"] for key in keys if key["id"] in disabled and any(other["id"] not in disabled and overlap(key, other) for other in keys)
    }
    if omit:
        keys[:] = [key for key in keys if key["id"] not in omit]
        for layer in result:
            for field in ("codes", "labels"):
                layer[field] = {ident: value for ident, value in layer[field].items() if ident not in omit}
    encoders = []
    for encoder in data.get("encoders", []):
        if len(encoder) != len(result) or any(not isinstance(pair, list) or len(pair) != 2 for pair in encoder):
            raise ValueError("encoder actions must have one counterclockwise/clockwise pair per layer")
        encoders.append({"layers": [{"ccw": str(pair[0]), "cw": str(pair[1])} for pair in encoder]})
    return result, {"encoders": encoders} if encoders else {}


def us_ansi():
    """Construct a conventional US ANSI keyboard without external data."""
    keys = []

    def add(code, x, y, width=1, height=1):
        keys.append({"id": f"k{len(keys)}", "x": x, "y": y, "w": width, "h": height, "angle": 0, "code": code})

    for code, x in [
        ("ESC", 0),
        ("F1", 2),
        ("F2", 3),
        ("F3", 4),
        ("F4", 5),
        ("F5", 6.5),
        ("F6", 7.5),
        ("F7", 8.5),
        ("F8", 9.5),
        ("F9", 11),
        ("F10", 12),
        ("F11", 13),
        ("F12", 14),
        ("PRINTSCREEN", 16),
        ("SCROLLLOCK", 17),
        ("PAUSE", 18),
    ]:
        add(code, x, 0)
    rows = [
        (1.5, [("GRAVE", 1), *[(str(i), 1) for i in range(1, 10)], ("0", 1), ("MINUS", 1), ("EQUAL", 1), ("BACKSPACE", 2)]),
        (2.5, [("TAB", 1.5), *[(c, 1) for c in "QWERTYUIOP"], ("LEFTBRACE", 1), ("RIGHTBRACE", 1), ("BACKSLASH", 1.5)]),
        (3.5, [("CAPSLOCK", 1.75), *[(c, 1) for c in "ASDFGHJKL"], ("SEMICOLON", 1), ("APOSTROPHE", 1), ("ENTER", 2.25)]),
        (4.5, [("LEFTSHIFT", 2.25), *[(c, 1) for c in "ZXCVBNM"], ("COMMA", 1), ("PERIOD", 1), ("SLASH", 1), ("RIGHTSHIFT", 2.75)]),
        (
            5.5,
            [
                ("LEFTCTRL", 1.25),
                ("LEFTSUPER", 1.25),
                ("LEFTALT", 1.25),
                ("SPACE", 6.25),
                ("RIGHTALT", 1.25),
                ("RIGHTSUPER", 1.25),
                ("MENU", 1.25),
                ("RIGHTCTRL", 1.25),
            ],
        ),
    ]
    for y, row in rows:
        x = 0
        for code, width in row:
            add(code, x, y, width)
            x += width
    for y, codes in [(1.5, ["INSERT", "HOME", "PAGEUP"]), (2.5, ["DELETE", "END", "PAGEDOWN"])]:
        for index, code in enumerate(codes):
            add(code, 16 + index, y)
    for code, x, y in [("UP", 17, 4.5), ("LEFT", 16, 5.5), ("DOWN", 17, 5.5), ("RIGHT", 18, 5.5)]:
        add(code, x, y)
    for y, row in [
        (1.5, ["NUMLOCK", "KPSLASH", "KPASTERISK", "KPMINUS"]),
        (2.5, ["KP7", "KP8", "KP9"]),
        (3.5, ["KP4", "KP5", "KP6"]),
        (4.5, ["KP1", "KP2", "KP3"]),
    ]:
        for i, code in enumerate(row):
            add(code, 19.5 + i, y)
    add("KPPLUS", 22.5, 2.5, 1, 2)
    add("KPENTER", 22.5, 4.5, 1, 2)
    add("KP0", 19.5, 5.5, 2)
    add("KPDOT", 21.5, 5.5)
    codes = {key["id"]: "KC_" + key.pop("code") for key in keys}
    return keys, [{"name": "US QWERTY", "codes": codes}]


def save_profile(directory, profile, replace=False):
    """Validate and atomically install user-owned files."""
    keys = profile["keys"]
    if not 1 <= len(keys) <= 256 or len({key["id"] for key in keys}) != len(keys):
        raise ValueError("keyboard requires 1-256 distinct keys")
    for key in keys:
        coords = [key[name] for name in ("x", "y", "w", "h")]
        if not all(isinstance(x, (int, float)) and math.isfinite(x) for x in coords):
            raise ValueError("nonfinite physical coordinate")
        if key["w"] <= 0 or key["h"] <= 0:
            raise ValueError("invalid physical key dimensions")
    if len(profile["layers"]) > 64:
        raise ValueError("too many layers")
    ident = profile["id"]
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", ident):
        raise ValueError("profile ID must use lowercase letters, numbers and hyphens")
    directory.mkdir(parents=True, exist_ok=True)
    destination = directory / f"{ident}.json"
    if destination.exists() and not replace:
        raise ValueError(f"{destination} exists; pass --replace")
    index_path = directory / "index.json"
    index = json.loads(index_path.read_text()) if index_path.exists() else {"profiles": []}
    entries = [entry for entry in index["profiles"] if entry["id"] != ident]
    entries.append({"id": ident, "name": profile["name"], "short": profile.get("short", "")})
    entries.sort(key=lambda entry: entry["name"].casefold())
    for path, data in [(destination, profile), (index_path, {"profiles": entries})]:
        temporary = path.with_suffix(".json.tmp")
        temporary.write_text(json.dumps(data, indent=2, ensure_ascii=True) + "\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    print(f"{profile['name']}: {len(keys)} keys, {len(profile['layers'])} layers -> {destination}")


def main():
    """Handle imports, listing and the built-in ANSI preset."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--directory", type=Path, default=Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "desktop-shell/keyboards"
    )
    commands = parser.add_subparsers(dest="command", required=True)
    imp = commands.add_parser("import")
    imp.add_argument("--id", required=True)
    imp.add_argument("--name", required=True)
    imp.add_argument("--short-name", default="")
    imp.add_argument("--geometry", type=Path, required=True)
    imp.add_argument("--layout")
    imp.add_argument("--keymap", type=Path)
    imp.add_argument("--replace", action="store_true")
    preset = commands.add_parser("preset")
    preset.add_argument("name", choices=["us-ansi"])
    preset.add_argument("--short-name", default="US")
    preset.add_argument("--replace", action="store_true")
    commands.add_parser("list")
    args = parser.parse_args()
    if args.command == "list":
        index = args.directory / "index.json"
        entries = json.loads(index.read_text())["profiles"] if index.exists() else []
        built_in = os.environ.get("DESKTOP_SHELL_BUILTIN_KEYBOARD")
        if built_in and not any(entry["id"] == "us-ansi" for entry in entries):
            profile = json.loads(Path(built_in).read_text())
            entries.append({"id": profile["id"], "name": profile["name"]})
        for entry in sorted(entries, key=lambda item: item["name"].casefold()):
            print(f"{entry['id']}\t{entry['name']}")
        return
    if args.command == "preset":
        keys, layers = us_ansi()
        profile = {"version": 1, "id": "us-ansi", "name": "US ANSI (104)", "short": args.short_name, "keys": keys, "layers": layers}
    else:
        keys = geometry(args.geometry, args.layout)
        layers, extras = firmware_layers(args.keymap, keys) if args.keymap else ([], {})
        profile = {"version": 1, "id": args.id, "name": args.name, "short": args.short_name, "keys": keys, "layers": layers, **extras}
    save_profile(args.directory, profile, args.replace)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, IndexError, TypeError) as exc:
        sys.exit(f"desktop-shell-keyboards: {exc}")
