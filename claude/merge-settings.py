#!/usr/bin/env python3
"""Merge claude/settings.json from dotfiles into ~/.claude/settings.json.

~/.claude/settings.json also holds keys that other tools write (the team
installer, the SB1 setup, /config), so dotfiles cannot own the whole file.
This script changes only these parts:

  - env: sets each variable in claude/settings.json.
  - statusLine and editorMode: sets them as in claude/settings.json.
  - hooks: removes the hook groups whose commands run a script in
    ~/.config/tmux/ or ~/dotfiles/agents/hooks/, for all events, then adds
    the groups in claude/settings.json. An event with no groups left is
    removed. Hooks from other sources stay.

ln.sh runs the script. Run it again after a change to claude/settings.json.
"""

import argparse
import json
import os
import sys
import tempfile
from pathlib import Path

SOURCE = Path(__file__).resolve().parent / "settings.json"
TARGET = Path.home() / ".claude" / "settings.json"
MARKERS = ("/.config/tmux/", "/dotfiles/agents/hooks/")
OWNED_KEYS = ("statusLine", "editorMode")


def is_ours(group):
    return any(
        marker in hook.get("command", "")
        for hook in group.get("hooks", [])
        for marker in MARKERS
    )


def merge(settings, ours):
    settings.setdefault("env", {}).update(ours.get("env", {}))
    for key in OWNED_KEYS:
        if key in ours:
            settings[key] = ours[key]
    hooks = settings.setdefault("hooks", {})
    our_hooks = ours.get("hooks", {})
    for event in set(hooks) | set(our_hooks):
        groups = [group for group in hooks.get(event, []) if not is_ours(group)]
        groups += our_hooks.get(event, [])
        if groups:
            hooks[event] = groups
        else:
            hooks.pop(event, None)
    return settings


def write(path, settings):
    """Write atomically and keep the file mode, because the file holds settings for AWS."""
    mode = path.stat().st_mode & 0o777 if path.exists() else 0o600
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".settings.", suffix=".json")
    with os.fdopen(fd, "w") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-n", "--dry-run", action="store_true", help="show the result, do not write it")
    args = parser.parse_args()

    ours = json.loads(SOURCE.read_text())
    before = json.loads(TARGET.read_text()) if TARGET.exists() else {}
    after = merge(json.loads(json.dumps(before)), ours)

    if after == before:
        print(f"{TARGET}: no change")
        return 0
    if args.dry_run:
        json.dump(after, sys.stdout, indent=2, ensure_ascii=False)
        print()
        return 0
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    write(TARGET, after)
    print(f"{TARGET}: merged env, hooks, {' and '.join(OWNED_KEYS)} from {SOURCE}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
