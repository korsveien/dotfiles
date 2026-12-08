#!/usr/bin/env python3
"""Status line for Claude Code: write the vim mode to tmux, then run statusbar.py.

Claude Code gives the status line command a JSON object on stdin. When vim
mode is on, vim.mode is "NORMAL", "INSERT" and so on. This script writes the
mode to the pane option @vim_mode of the tmux pane. tmux.conf reads the
option: in NORMAL, C-w h/j/k/l moves to another pane. In the other modes,
tmux sends C-w to Claude Code, which deletes a word.

The script then gives the same JSON to ~/.claude/statusbar.py, which
provision-dev installs, and prints its output.
"""

import json
import os
import subprocess
import sys
from pathlib import Path

STATUSBAR = Path.home() / ".claude" / "statusbar.py"


def vim_mode(raw):
    try:
        return (json.loads(raw).get("vim") or {}).get("mode")
    except ValueError:
        return None


def main():
    raw = sys.stdin.buffer.read()
    pane = os.environ.get("TMUX_PANE")
    if pane:
        mode = vim_mode(raw)
        option = ["@vim_mode", mode] if mode else ["-u", "@vim_mode"]
        subprocess.run(["tmux", "set-option", "-p", "-t", pane, *option],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if STATUSBAR.exists():
        return subprocess.run([str(STATUSBAR)], input=raw).returncode
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
