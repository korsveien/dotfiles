#!/usr/bin/env python3
"""Close tmux panes and windows, and open them again, as tabs in a browser.

  closed-tabs.py close <pane_id>   save the pane or its window, then kill it
  closed-tabs.py reopen            open the last closed pane or window again

"close" kills the pane if its window has more panes. Else it kills the window,
if the session has more windows. The last window of a session stays open.

For each pane, the script saves the directory and what runs in it:
  - Claude Code: the session ID, from ~/.claude/sessions/<pid>.json. "reopen"
    starts `claude --resume <id> --ide`.
  - nvim: the file and the line, over the address in @nvim_server.
  - Other programs: only the directory. "reopen" starts a shell there.

The saved panes and windows are in $XDG_STATE_HOME/tmux/closed-tabs.jsonl.
"""

import argparse
import json
import os
import shlex
import subprocess
import sys
from pathlib import Path

os.environ["PATH"] = "/opt/homebrew/bin:" + os.environ.get("PATH", "/usr/bin:/bin")

STATE_HOME = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
STACK = STATE_HOME / "tmux" / "closed-tabs.jsonl"
CLAUDE_DIR = Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude")
KEEP = 30


def tmux(*args, check=True):
    result = subprocess.run(["tmux", *args], capture_output=True, text=True)
    if check and result.returncode != 0:
        raise RuntimeError(f"tmux {args[0]}: {result.stderr.strip()}")
    return result.stdout.rstrip("\n")


def tmux_format(target, *names):
    fmt = "\t".join(f"#{{{name}}}" for name in names)
    return dict(zip(names, tmux("display-message", "-p", "-t", target, fmt).split("\t")))


def descendants(pid):
    """Return pid and all processes under it."""
    children = {}
    for line in subprocess.run(["ps", "-A", "-o", "pid=,ppid="], capture_output=True, text=True).stdout.splitlines():
        child, parent = line.split()
        children.setdefault(parent, []).append(child)
    found, todo = [], [str(pid)]
    while todo:
        current = todo.pop()
        found.append(current)
        todo.extend(children.get(current, []))
    return found


def claude_session(pane_pid):
    for pid in descendants(pane_pid):
        info = CLAUDE_DIR / "sessions" / f"{pid}.json"
        if info.exists():
            try:
                return json.loads(info.read_text())["sessionId"]
            except (ValueError, KeyError):
                return None
    return None


def nvim_position(server):
    if not server or not Path(server).exists():
        return None
    try:
        result = subprocess.run(
            ["nvim", "--server", server, "--remote-expr", "json_encode([expand('%:p'), line('.')])"],
            capture_output=True, text=True, timeout=2,
        )
        path, line = json.loads(result.stdout)
    except (subprocess.TimeoutExpired, ValueError):
        return {}
    return {"file": path, "line": line} if path else {}


def save_pane(pane_id):
    pane = tmux_format(pane_id, "pane_current_path", "pane_current_command", "pane_pid", "pane_title", "@nvim_server")
    saved = {"path": pane["pane_current_path"], "title": pane["pane_title"]}
    session = claude_session(pane["pane_pid"])
    if session:
        saved["claude_session"] = session
    elif pane["pane_current_command"] == "nvim":
        saved["nvim"] = nvim_position(pane["@nvim_server"]) or {}
    return saved


def push(entry):
    STACK.parent.mkdir(parents=True, exist_ok=True)
    lines = STACK.read_text().splitlines() if STACK.exists() else []
    lines.append(json.dumps(entry, ensure_ascii=False))
    STACK.write_text("\n".join(lines[-KEEP:]) + "\n")


def pop():
    if not STACK.exists():
        return None
    lines = STACK.read_text().splitlines()
    if not lines:
        return None
    STACK.write_text("".join(line + "\n" for line in lines[:-1]))
    return json.loads(lines[-1])


def close(pane_id):
    info = tmux_format(pane_id, "window_id", "window_panes", "session_windows", "session_name",
                       "window_index", "window_name", "window_layout", "automatic-rename")
    if int(info["window_panes"]) > 1:
        push({"kind": "pane", "window_id": info["window_id"], "pane": save_pane(pane_id)})
        tmux("kill-pane", "-t", pane_id)
    elif int(info["session_windows"]) > 1:
        panes = tmux("list-panes", "-t", info["window_id"], "-F", "#{pane_id}").splitlines()
        push({
            "kind": "window",
            "session": info["session_name"],
            "index": int(info["window_index"]),
            "name": info["window_name"],
            "auto_name": info["automatic-rename"] == "1",
            "layout": info["window_layout"],
            "panes": [save_pane(p) for p in panes],
        })
        tmux("kill-window", "-t", info["window_id"])
    return 0


def command(pane):
    """Return the command that starts what ran in the pane, or [] for a shell."""
    if "claude_session" in pane:
        claude = f"claude --resume {shlex.quote(pane['claude_session'])} --ide"
        # fish stays in the pane when Claude Code stops.
        return ["fish", "-C", claude]
    if "nvim" in pane:
        position = pane["nvim"]
        if position.get("file"):
            return ["nvim", f"+{position.get('line', 1)}", "--", position["file"]]
        return ["nvim"]
    return []


def reopen():
    entry = pop()
    if not entry:
        tmux("display-message", "Nothing to reopen", check=False)
        return 0

    if entry["kind"] == "pane":
        pane = entry["pane"]
        alive = tmux("display-message", "-p", "-t", entry["window_id"], "#{window_id}", check=False)
        if alive == entry["window_id"]:
            tmux("split-window", "-h", "-t", entry["window_id"], "-c", pane["path"], *command(pane))
            tmux("select-window", "-t", entry["window_id"])
        else:
            tmux("new-window", "-c", pane["path"], *command(pane))
        tmux("display-message", f"Reopened {pane['title']}", check=False)
        return 0

    session, index = entry["session"], entry["index"]
    taken = tmux("display-message", "-p", "-t", f"{session}:{index}", "#{window_index}", check=False)
    place = ["-b", "-t", f"{session}:{index}"] if taken == str(index) else ["-t", f"{session}:{index}"]
    name = [] if entry["auto_name"] else ["-n", entry["name"]]
    first, *rest = entry["panes"]
    window = tmux("new-window", "-P", "-F", "#{window_id}", *place, *name, "-c", first["path"], *command(first))
    for pane in rest:
        tmux("split-window", "-t", window, "-c", pane["path"], *command(pane))
    if rest:
        tmux("select-layout", "-t", window, entry["layout"], check=False)
    tmux("display-message", f"Reopened {entry['name']}", check=False)
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("close", help="save and kill a pane or its window").add_argument("pane_id")
    sub.add_parser("reopen", help="open the last closed pane or window again")
    args = parser.parse_args()
    try:
        return close(args.pane_id) if args.action == "close" else reopen()
    except RuntimeError as error:
        print(error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
