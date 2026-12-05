#!/usr/bin/env python3
"""Check whether external desktop preferences have an explicit reset scope."""

import json
import os
from pathlib import Path

state = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "desktop-shell"


def overrides(path, field=None):
    """Report stored overrides, including malformed state that reset can clear."""
    if not path.exists():
        return False
    try:
        data = json.loads(path.read_text())
        if field is not None:
            data = data.get(field, {})
        return bool(data)
    except (OSError, ValueError, AttributeError):
        return True


def available():
    """Detect only settings changed by the global restore operation."""
    wallpapers = state / "wallpapers"
    return (
        overrides(state / "capture-locations.json") or overrides(wallpapers / "policy.json", "overrides") or any(wallpapers.glob("*.wall"))
    )


if __name__ == "__main__":
    print(json.dumps({"available": available()}))
