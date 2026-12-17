#!/usr/bin/env python3
"""Move the focus to the Claude Code pane of a tmux window, in insert mode.

tmux.conf runs this script for C-Space in a pane that is not Claude Code. The
script selects the first Claude Code or OpenCode pane of the window. If the
Claude Code prompt is in vim normal mode, it sends "i", so the person can type
at once. OpenCode has no vim mode, so the script sends nothing to it.

claude-statusline.py writes the vim mode to the pane option @vim_mode. A
background job runs under the daemon, without TMUX_PANE, and does not write
the option. Then the script does not know the mode and sends nothing.
"""

import subprocess
import sys

# pane_current_command of the panes that the script selects.
AGENTS = ("claude", "opencode")


def tmux(*args):
    return subprocess.run(["tmux", *args], capture_output=True, text=True).stdout


def main():
    window = sys.argv[1]
    panes = tmux("list-panes", "-t", window, "-F", "#{pane_id}\t#{pane_current_command}\t#{@vim_mode}")
    for line in panes.splitlines():
        pane, command, mode = line.split("\t")
        if command in AGENTS:
            tmux("select-pane", "-t", pane)
            if mode == "NORMAL":
                tmux("send-keys", "-t", pane, "i")
            return 0
    tmux("display-message", "No Claude Code or OpenCode pane in this window")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
