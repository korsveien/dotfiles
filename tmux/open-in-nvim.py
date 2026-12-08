#!/usr/bin/env python3
"""Open a file in the nvim pane of the current tmux window.

kitty runs this script for file:// links (kitty/open-actions.conf). The
fragment is the URL fragment, for example "L93". tmux runs the script for
"prefix e" without a path. Then the script only selects the nvim pane.
The /vim command in Claude Code (the nvim-pane mod) runs it with or without
a path.

With --review, the path is a directory in a git repository. The script
shows the changes of the branch in the nvim pane, with the nvim module
branch_diff.lua. /vimdiff in Claude Code runs the script this way.

The nvim pane is the pane with the pane option @nvim_server. The nvim
module tmux_pane.lua sets this option. If the window has no nvim pane, the
script splits the window and starts nvim to the right. Outside tmux, the
script opens the file in Zed. Directories and binary files go to `open`.
"""

import argparse
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# kitty started from the Dock does not have Homebrew in PATH.
os.environ["PATH"] = "/opt/homebrew/bin:" + os.environ.get("PATH", "/usr/bin:/bin")


def run(*cmd):
    """Run cmd. Return stdout, or None if the command fails."""
    result = subprocess.run(cmd, capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stderr.strip(), file=sys.stderr)
        return None
    return result.stdout.rstrip("\n")


def is_text_file(path):
    """A path that does not exist opens as a new buffer in nvim."""
    if not path.exists():
        return True
    if not path.is_file():
        return False
    with path.open("rb") as f:
        return b"\0" not in f.read(8192)


def vim_string(value):
    return "'" + value.replace("'", "''") + "'"


def find_nvim_pane(window):
    """Return (pane_id, server) of the nvim pane in window, or None."""
    panes = run("tmux", "list-panes", "-t", window, "-F",
                "#{pane_active}\t#{pane_id}\t#{@nvim_server}")
    candidates = []
    for line in (panes or "").splitlines():
        active, pane, server = line.split("\t")
        if server and Path(server).exists():
            candidates.append((active == "1", pane, server))
    # The link is in the active pane. An nvim in another pane comes first.
    candidates.sort()
    return candidates[0][1:] if candidates else None


def open_in_nvim(server, path, line):
    expr = f"v:lua.require'tmux_pane'.open({vim_string(str(path))}, {line})"
    return run("nvim", "--server", server, "--remote-expr", expr) is not None


def review_expr(directory, base):
    return f"require'branch_diff'.open({vim_string(str(directory))}, {vim_string(base)})"


def review(window, directory, base):
    """Show the branch diff of directory in the nvim pane of window."""
    found = find_nvim_pane(window)
    if found:
        pane, server = found
        if run("nvim", "--server", server, "--remote-expr", "v:lua." + review_expr(directory, base)) is not None:
            run("tmux", "select-pane", "-t", pane)
            return 0

    nvim = [shutil.which("nvim") or "nvim", "-c", "lua " + review_expr(directory, base)]
    split = run("tmux", "split-window", "-h", "-t", window, "-c", str(directory), *nvim)
    return 0 if split is not None else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--window", help="tmux window ID. Default: the current window.")
    parser.add_argument("--review", action="store_true",
                        help="show the changes of the branch of the directory in path")
    parser.add_argument("--base", default="",
                        help="with --review: the commit to compare with. Default: the merge base with origin")
    parser.add_argument("path", nargs="?", type=Path, help="the file to open")
    parser.add_argument("fragment", nargs="?", default="", help='the line, for example "L93"')
    args = parser.parse_args()

    if args.review:
        window = args.window or run("tmux", "display-message", "-p", "#{window_id}")
        if not window:
            print("--review needs tmux.", file=sys.stderr)
            return 1
        return review(window, (args.path or Path.cwd()).absolute(), args.base)

    # A relative path is relative to the caller, not to the nvim pane.
    path = args.path.absolute() if args.path else None
    match = re.search(r"\d+", args.fragment)
    line = int(match.group()) if match else 0

    if path and not is_text_file(path):
        return 0 if run("open", str(path)) is not None else 1

    window = args.window or run("tmux", "display-message", "-p", "#{window_id}")
    if not window:
        if not path:
            return 1
        target = f"{path}:{line}" if line else str(path)
        return 0 if run("zed", target) is not None else 1

    found = find_nvim_pane(window)
    if found:
        pane, server = found
        if not path or open_in_nvim(server, path, line):
            run("tmux", "select-pane", "-t", pane)
            return 0

    nvim = [shutil.which("nvim") or "nvim"]
    if path:
        nvim += ([f"+{line}"] if line else []) + ["--", str(path)]
    split = run("tmux", "split-window", "-h", "-t", window, "-c", "#{pane_current_path}", *nvim)
    return 0 if split is not None else 1


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except KeyboardInterrupt:
        raise SystemExit(130)
