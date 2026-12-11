#!/usr/bin/env python3
"""Import keyboard geometry and saved firmware mappings for the desktop shortcut viewer."""

import argparse
import json
import math
import os
import re
import sys
from pathlib import Path


def load_json(path):
    """Read QMK-compatible JSON, including comments and trailing commas."""
    source = Path(path).read_text()
    # QMK's metadata permits JSONC comments. Preserve // inside quoted URLs.
    cleaned = []
    quoted = escaped = False
    i = 0
    while i < len(source):
        ch = source[i]
        if quoted:
            cleaned.append(ch)
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif ch == '"':
                quoted = False
        elif ch == '"':
            quoted = True
            cleaned.append(ch)
        elif source[i : i + 2] == "//":
            i = source.find("\n", i)
            if i < 0:
                break
            continue
        elif source[i : i + 2] == "/*":
            end = source.find("*/", i + 2)
            if end < 0:
                raise ValueError("unterminated JSONC comment")
            i = end + 2
            continue
        else:
            cleaned.append(ch)
        i += 1
    return json.loads(re.sub(r",\s*([}\]])", r"\1", "".join(cleaned)))


def physical_keys(path, layout_name=None):
    """Extract physical positions and matrix identities from a layout."""
    if Path(path).suffix in {".dtsi", ".dts"}:
        source = Path(path).read_text()
        # ZMK position entries specify width, height, x, y, rotation in centimm.
        entries = re.findall(r"&key_physical_attrs\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)", source)
        if not entries:
            raise ValueError("no ZMK key_physical_attrs positions found")
        return [
            {
                "id": f"k{i}",
                "x": (int(x) - int(w) / 2) / 100,
                "y": (int(y) - int(h) / 2) / 100,
                "w": int(w) / 100,
                "h": int(h) / 100,
                "angle": int(angle),
            }
            for i, (w, h, x, y, angle) in enumerate(entries)
        ]

    data = load_json(path)
    layouts = data.get("layouts", {})
    if layout_name is None:
        if len(layouts) != 1:
            raise ValueError("choose one of these layouts with --layout: " + ", ".join(layouts))
        layout_name = next(iter(layouts))
    if layout_name not in layouts:
        raise ValueError(f"layout {layout_name!r} not found")
    entries = layouts[layout_name].get("layout", [])
    if not entries:
        raise ValueError("layout contains no keys")

    result = []
    for index, entry in enumerate(entries):
        w, h = float(entry.get("w", 1)), float(entry.get("h", 1))
        x, y = float(entry["x"]), float(entry["y"])
        angle = float(entry.get("r", 0))
        # QMK/KLE rotation pivots apply to the key's entire rectangle.
        cx, cy = x + w / 2, y + h / 2
        if angle:
            radians = math.radians(angle)
            ox, oy = float(entry.get("rx", 0)), float(entry.get("ry", 0))
            dx, dy = cx - ox, cy - oy
            cx = ox + dx * math.cos(radians) - dy * math.sin(radians)
            cy = oy + dx * math.sin(radians) + dy * math.cos(radians)
        matrix = entry.get("matrix")
        key_id = f"m{matrix[0]}-{matrix[1]}" if matrix else f"k{index}"
        key = {"id": key_id, "x": round(cx - w / 2, 4), "y": round(cy - h / 2, 4), "w": w, "h": h, "angle": angle}
        if matrix:
            key["matrix"] = matrix
        result.append(key)
    return result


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


def mapping_layers(path, keys):
    """Associate saved layer keycodes with physical matrix positions."""
    data = load_json(path)
    oryx = data.get("layout", {}).get("revision", {}) if isinstance(data.get("layout"), dict) else {}
    if isinstance(oryx.get("layers"), list):
        layers = oryx["layers"]
        if any(len(layer.get("keys", [])) != len(keys) for layer in layers):
            raise ValueError("Oryx layer size does not match the keyboard geometry")
        result = []
        for index, layer in enumerate(layers):
            codes = {}
            for position, key in enumerate(keys):
                code = (layer["keys"][position].get("tap") or {}).get("code")
                if code:
                    codes[key["id"]] = code
            result.append({"name": layer.get("title") or f"Layer {index}", "codes": codes})
        return result

    layers = data.get("layers", data.get("layout"))
    if not isinstance(layers, list):
        raise ValueError("keymap has no VIA/Vial/QMK layers")

    matrix_keys = [key for key in keys if "matrix" in key]
    rows = 1 + max((key["matrix"][0] for key in matrix_keys), default=-1)
    cols = 1 + max((key["matrix"][1] for key in matrix_keys), default=-1)
    result = []
    for index, layer in enumerate(layers):
        if layer and isinstance(layer[0], list):
            if len(layer) < rows or any(
                len(layer[r]) <= max((k["matrix"][1] for k in matrix_keys if k["matrix"][0] == r), default=-1) for r in range(rows)
            ):
                raise ValueError(f"layer {index} does not contain required matrix positions")
            codes = {key["id"]: layer[key["matrix"][0]][key["matrix"][1]] for key in matrix_keys}
        elif rows > 0 and cols > 0 and len(layer) == rows * cols:
            codes = {key["id"]: layer[key["matrix"][0] * cols + key["matrix"][1]] for key in matrix_keys}
        elif len(layer) == len(keys):
            codes = {key["id"]: layer[i] for i, key in enumerate(keys)}
        else:
            raise ValueError(f"layer {index}: {len(layer)} entries cannot map to {len(keys)} keys ({rows}x{cols} matrix)")
        result.append({"name": f"Layer {index}", "codes": codes})
    return result


def save_profile(directory, profile, replace=False):
    """Write a validated profile and update the local profile index."""
    keys = profile["keys"]
    if not 1 <= len(keys) <= 256 or len({key["id"] for key in keys}) != len(keys):
        raise ValueError("keyboard requires 1-256 uniquely identified keys")
    for key in keys:
        values = [key.get(name, 0) for name in ("x", "y", "w", "h", "angle")]
        if not all(isinstance(value, (int, float)) and math.isfinite(value) for value in values):
            raise ValueError("keyboard coordinates and dimensions must be finite")
        if not 0 < key["w"] <= 100 or not 0 < key["h"] <= 100:
            raise ValueError("key dimensions must be positive and bounded")
    if len(profile["layers"]) > 64:
        raise ValueError("keyboard cannot contain more than 64 layers")
    directory.mkdir(parents=True, exist_ok=True)
    ident = profile["id"]
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", ident):
        raise ValueError("profile ID must contain only lowercase letters, digits and hyphens")
    dest = directory / f"{ident}.json"
    if dest.exists() and not replace:
        raise ValueError(f"{dest} exists; use --replace to overwrite it")
    index_path = directory / "index.json"
    index = load_json(index_path) if index_path.exists() else {"profiles": []}
    others = [entry for entry in index["profiles"] if entry["id"] != ident]
    others.append({"id": ident, "name": profile["name"]})
    others.sort(key=lambda entry: entry["name"].casefold())
    for path, data in [(dest, profile), (index_path, {"profiles": others})]:
        temporary = path.with_suffix(path.suffix + ".tmp")
        temporary.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
        os.chmod(temporary, 0o600)
        os.replace(temporary, path)
    print(f"Installed {profile['name']}: {len(profile['keys'])} keys, {len(profile['layers'])} layers -> {dest}")


def main():
    """Dispatch the profile importer command-line interface."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--directory", type=Path, default=Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "desktop-shell/keyboards"
    )
    sub = parser.add_subparsers(dest="command", required=True)
    imp = sub.add_parser("import", help="import QMK or ZMK geometry and optional VIA/Vial/QMK JSON keymap")
    imp.add_argument("--id", required=True)
    imp.add_argument("--name", required=True)
    imp.add_argument("--geometry", type=Path, required=True)
    imp.add_argument("--layout")
    imp.add_argument("--keymap", type=Path)
    imp.add_argument("--replace", action="store_true")
    preset = sub.add_parser("preset", help="install the generic US ANSI keyboard")
    preset.add_argument("name", choices=["us-ansi"])
    preset.add_argument("--replace", action="store_true")
    sub.add_parser("list", help="list installed profiles")

    args = parser.parse_args()
    if args.command == "list":
        index = args.directory / "index.json"
        for entry in load_json(index)["profiles"] if index.exists() else []:
            print(f"{entry['id']}\t{entry['name']}")
        return
    if args.command == "preset":
        keys, layers = us_ansi()
        profile = {"version": 1, "id": "us-ansi", "name": "US ANSI (104)", "keys": keys, "layers": layers}
    else:
        keys = physical_keys(args.geometry, args.layout)
        layers = mapping_layers(args.keymap, keys) if args.keymap else []
        profile = {"version": 1, "id": args.id, "name": args.name, "keys": keys, "layers": layers}
    save_profile(args.directory, profile, args.replace)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, json.JSONDecodeError) as exc:
        sys.exit(f"keyboard-profiles: {exc}")
