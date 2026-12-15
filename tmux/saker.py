#!/usr/bin/env python3
"""Show the subtasks of a task in one tmux tab, with a sidebar on the left.

A task is a tmux window (a tab) in the session you work in. Each subtask is a
tmux window with a sidebar, Claude Code and nvim. The tab shows the window of
the selected subtask. The windows of the other subtasks are in a hidden
session, _sak-<task>. "select" swaps the window of the subtask into the tab
(swap-window). The processes in the panes continue to run.

tmux-resurrect does not save tmux options. The data of a task is therefore in
~/.local/state/saker/<task>.json: the subtasks, the name of the tab and the
selected subtask. In the hidden session, the window name is the id of the
subtask, and tmux-resurrect saves window names.

Window options. resolve() sets them again after a restore:
  @sak_task, @sak_id    the task and the subtask of the window
  @sak_gate, @sak_card  status and one line from the last card (Stop hook)
  @task_status          the status of all the subtasks, for the icon in the tab
Pane options:
  @sak_sidebar          the task of the sidebar pane
  @vim_mode             NORMAL on the sidebar, so C-w h/j/k/l moves between panes

Commands:
  open       make the current window the tab of a task and start the sidebar
  start      make a worktree and a subtask window, and start Claude Code
  adopt      move an existing window into a task as a subtask
  select     show a subtask in the tab
  sidebar    toggle the sidebars of the task (C-h in tmux.conf)
  next       show the next subtask that waits for you, in any task
  list       print the subtasks
  stop-hook  read the card from the last answer (Claude Code Stop hook)
"""

import argparse
import fcntl
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path

STATE_DIR = Path.home() / ".local" / "state" / "saker"
SIDEBAR = Path(__file__).resolve().parent / "sidepanel.py"
SIDEBAR_WIDTH = 26  # Start width. select() keeps the width of the sidebar in the tab.
SYNC_WAIT_S = 0.08
HIDDEN_PREFIX = "_sak-"
WINDOW_FIELDS = ("window_id", "session_name", "window_name", "@sak_task", "@sak_id",
                 "@agent_status", "@sak_gate", "@sak_card", "@task_status")


def tmux(*args, check=False):
    result = subprocess.run(["tmux", *args], capture_output=True, text=True)
    if check and result.returncode != 0:
        raise SystemExit(f"tmux {args[0]}: {result.stderr.strip()}")
    return result.stdout


def hidden(task):
    return f"{HIDDEN_PREFIX}{task}"


def has_session(name):
    return subprocess.run(["tmux", "has-session", "-t", f"={name}"], capture_output=True).returncode == 0


# State file


def state_path(task):
    return STATE_DIR / f"{task}.json"


def load(task):
    return json.loads(state_path(task).read_text())


def save(state):
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=STATE_DIR, prefix=".state.", suffix=".json")
    with os.fdopen(fd, "w") as f:
        json.dump(state, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.replace(tmp, state_path(state["key"]))


def tasks():
    return [p.stem for p in sorted(STATE_DIR.glob("*.json"))]


@contextmanager
def locked(task):
    """Let one process at a time change the windows and the state of the task.

    Each sidebar is a process that can call select(). Without the lock, two
    calls can swap the same windows, and the state file then names another
    subtask than the one in the tab.
    """
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    with open(STATE_DIR / f".{task}.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def add_subtask(state, entry):
    state["subtasks"] = [s for s in state["subtasks"] if s["id"] != entry["id"]] + [entry]
    state["subtasks"].sort(key=lambda s: (not s.get("main"), s["id"]))


# Windows and subtasks


def windows():
    out = tmux("list-windows", "-a", "-F", "\t".join(f"#{{{f}}}" for f in WINDOW_FIELDS))
    return [dict(zip(WINDOW_FIELDS, line.split("\t"))) for line in out.splitlines()
            if line.count("\t") == len(WINDOW_FIELDS) - 1]


def tag(window, task, sub_id):
    tmux("set-option", "-w", "-t", window["window_id"], "@sak_task", task, ";",
         "set-option", "-w", "-t", window["window_id"], "@sak_id", sub_id)
    window["@sak_task"], window["@sak_id"] = task, sub_id


def resolve(state, wins):
    """Return a map from subtask id to window. Tag the windows again after a restore."""
    task = state["key"]
    ids = {s["id"] for s in state["subtasks"]}
    found = {w["@sak_id"]: w for w in wins if w["@sak_task"] == task and w["@sak_id"] in ids}
    for w in wins:
        if w["session_name"] == hidden(task) and w["window_name"] in ids - found.keys():
            tag(w, task, w["window_name"])
            found[w["window_name"]] = w
    active = state["active"]
    if active not in found:
        tab = next((w for w in wins if not w["session_name"].startswith(HIDDEN_PREFIX)
                    and not w["@sak_task"] and w["window_name"] == state["tab"]), None)
        if tab:
            tag(tab, task, active)
            found[active] = tab
    return found


@dataclass
class Subtask:
    id: str
    label: str
    issue: str
    main: bool
    window: dict

    @property
    def agent(self):
        return (self.window or {}).get("@agent_status") or "idle"

    @property
    def gate(self):
        return (self.window or {}).get("@sak_gate", "")

    @property
    def card(self):
        return (self.window or {}).get("@sak_card", "")

    @property
    def needs_user(self):
        """An agent works until it needs the user, so an idle subtask waits for the user."""
        if self.main or not self.window:
            return False
        if self.agent in ("waiting", "error"):
            return True
        return self.agent in ("idle", "done") and self.gate.lower() != "ferdig"


def shown(state, found):
    """Return the id of the subtask in the tab, or None.

    The tab is the window of the task that is not in the hidden session. Prefer
    state["active"] if more than one window is outside the hidden session.
    """
    ids = [sub_id for sub_id, w in found.items() if not w["session_name"].startswith(HIDDEN_PREFIX)]
    return state["active"] if state["active"] in ids else next(iter(ids), None)


def subtasks(state, found):
    return [Subtask(s["id"], s.get("label", ""), s.get("issue", ""), bool(s.get("main")), found.get(s["id"]))
            for s in state["subtasks"]]


def task_status(subs):
    if any(s.needs_user for s in subs):
        return "waiting"
    if any(s.agent == "working" for s in subs if not s.main):
        return "working"
    return ""


# Panes
#
# Each subtask window has its own sidebar pane. A switch is then one
# swap-window, and no pane in the tab changes its size.


def panes(window_id):
    out = tmux("list-panes", "-t", window_id, "-F", "#{pane_left}\t#{pane_top}\t#{pane_id}\t#{@sak_sidebar}")
    return [line.split("\t") for line in out.splitlines()]


def sidebar_in(window_id):
    return next((pane for _, _, pane, owner in panes(window_id) if owner), "")


def work_pane(window_id):
    """Return the leftmost pane that is not the sidebar: Claude Code."""
    candidates = sorted((int(left), int(top), pane) for left, top, pane, owner in panes(window_id) if not owner)
    return candidates[0][2] if candidates else ""


def add_sidebar(task, window_id, width=SIDEBAR_WIDTH):
    """Start a sidebar on the left of the window, if the window has none. Keep the focus."""
    if sidebar_in(window_id):
        return
    pane = tmux("split-window", "-fhbd", "-P", "-F", "#{pane_id}", "-l", str(width), "-t", window_id,
                str(SIDEBAR), task, check=True).strip()
    mark_sidebar(pane, task)


def mark_sidebar(pane, task):
    """Mark the pane as the sidebar of the task.

    @vim_mode NORMAL makes tmux read C-w h/j/k/l in the sidebar, as in nvim.
    See the C-w binding in tmux.conf.
    """
    tmux("set-option", "-p", "-t", pane, "@sak_sidebar", task, ";",
         "set-option", "-p", "-t", pane, "@vim_mode", "NORMAL")


# Commands


def select(task, target, focus_work=False):
    """Show the subtask in the tab. Return the window of the subtask.

    The subtask in the tab comes from tmux, not from the state file, so a
    state file that names another subtask does not swap two hidden windows.
    All the changes are in one tmux command list, so tmux draws the screen once.
    Before the swap, the hidden window gets the size of the tab, and its sidebar
    gets the width of the sidebar in the tab.
    """
    with locked(task):
        return _select(task, target, focus_work)


def _select(task, target, focus_work):
    state = load(task)
    found = resolve(state, windows())
    if target not in found:
        raise SystemExit(f"select: no window for {task}/{target}")
    current = shown(state, found)
    if current is None:
        raise SystemExit(f"select: no window of {task} is in a tab")
    target_window = found[target]["window_id"]
    if target == current:
        if state["active"] != target:
            state["active"] = target
            save(state)
        if focus_work and work_pane(target_window):
            tmux("select-pane", "-t", work_pane(target_window))
        return target_window

    current_window = found[current]["window_id"]
    if state.get("sidebar", True):
        add_sidebar(task, target_window)
    size =tmux("display-message", "-p", "-t", current_window, "#{window_width}\t#{window_height}").strip().split("\t")
    current_sidebar = sidebar_in(current_window)
    width = tmux("display-message", "-p", "-t", current_sidebar, "#{pane_width}").strip() if current_sidebar else ""
    target_sidebar = sidebar_in(target_window)
    focus = work_pane(target_window) if focus_work else target_sidebar

    commands = [["resize-window", "-t", target_window, "-x", size[0], "-y", size[1]]]
    if width and target_sidebar:
        commands.append(["resize-pane", "-t", target_sidebar, "-x", width])
    if focus:
        commands.append(["select-pane", "-t", focus])
    commands += [
        ["swap-window", "-d", "-s", current_window, "-t", target_window],
        # resize-window sets window-size to manual. The tab follows the client again.
        ["set-option", "-w", "-u", "-t", target_window, "window-size"],
        ["rename-window", "-t", target_window, state["tab"]],
        ["rename-window", "-t", current_window, current],
        ["set-option", "-w", "-u", "-t", current_window, "@task_status"],
    ]
    # The sidebar in the hidden window draws again with the new state before
    # the swap, so the tab does not show an old sidebar.
    state["active"] = target
    save(state)
    if target_sidebar:
        tmux("send-keys", "-t", target_sidebar, "F12")
        time.sleep(SYNC_WAIT_S)
    chain = []
    for command in commands:
        chain += [*command, ";"]
    tmux(*chain[:-1], check=True)
    return target_window


def cmd_select(args):
    select(args.task, args.id, args.focus)


def set_sidebars(task, on):
    """Start or stop the sidebars in all the windows of the task.

    The state file keeps the choice, so select() does not start a sidebar
    when the sidebars are off.
    """
    with locked(task):
        state = load(task)
        state["sidebar"] = on
        save(state)
        for window in resolve(state, windows()).values():
            if on:
                add_sidebar(task, window["window_id"])
            elif sidebar_in(window["window_id"]):
                tmux("kill-pane", "-t", sidebar_in(window["window_id"]))


def cmd_sidebar(args):
    """Toggle the sidebar (C-h in tmux.conf).

    If the focus is in the sidebar, stop the sidebars and move the focus to
    Claude Code. Else start the sidebars and move the focus to the sidebar.
    """
    task, in_sidebar = tmux("display-message", "-p", "-t", args.window,
                            "#{@sak_task}\t#{@sak_sidebar}").strip("\n").split("\t")
    if not task:
        return
    if in_sidebar:
        tmux("select-pane", "-t", work_pane(args.window))
        set_sidebars(task, False)
    else:
        set_sidebars(task, True)
        tmux("select-pane", "-t", sidebar_in(args.window))


def cmd_next(args):
    wins = windows()
    waiting = []
    for task in tasks():
        state = load(task)
        waiting += [(task, s.id) for s in subtasks(state, resolve(state, wins)) if s.needs_user]
    if not waiting:
        tmux("display-message", "-c", args.client, "Ingen deloppgaver venter på deg")
        return
    current = tmux("display-message", "-p", "-c", args.client, "#{@sak_task}\t#{@sak_id}").strip()
    pair = tuple(current.split("\t")) if "\t" in current else ()
    task, sub_id = waiting[(waiting.index(pair) + 1) % len(waiting)] if pair in waiting else waiting[0]
    window = select(task, sub_id, focus_work=True)
    target = tmux("display-message", "-p", "-t", window, "#{session_name}:#{window_index}").strip()
    tmux("switch-client", "-c", args.client, "-t", target)


def cmd_open(args):
    pane = args.pane or os.environ.get("TMUX_PANE", "")
    window_id, window_name, path = tmux("display-message", "-p", "-t", pane,
                                        "#{window_id}\t#{window_name}\t#{pane_current_path}").strip().split("\t")
    if state_path(args.task).exists():
        state = load(args.task)
    else:
        state = {"key": args.task, "tab": window_name, "active": "0",
                 "subtasks": [{"id": "0", "label": args.label, "main": True, "worktree": path}]}
        save(state)
        tmux("set-option", "-w", "-t", window_id, "@sak_task", args.task, ";",
             "set-option", "-w", "-t", window_id, "@sak_id", "0")
    set_sidebars(args.task, True)


def place_in_hidden(task, window_id):
    """Move a window into the hidden session of the task."""
    session = hidden(task)
    if has_session(session):
        tmux("move-window", "-d", "-s", window_id, "-t", f"{session}:", check=True)
        return
    placeholder = tmux("new-session", "-d", "-P", "-F", "#{window_id}", "-s", session, check=True).strip()
    tmux("move-window", "-d", "-s", window_id, "-t", f"{session}:", check=True)
    tmux("kill-window", "-t", placeholder)


def cmd_adopt(args):
    state = load(args.task)
    window_id, path = tmux("display-message", "-p", "-t", args.window,
                           "#{window_id}\t#{pane_current_path}").strip().split("\t")
    place_in_hidden(args.task, window_id)
    tmux("rename-window", "-t", window_id, args.id)
    tag({"window_id": window_id}, args.task, args.id)
    add_sidebar(args.task, window_id)
    add_subtask(state, {"id": args.id, "label": args.label, "issue": args.issue or "", "worktree": path})
    save(state)


def issue_branch_name(nr, title):
    """Make the same branch name as _issue_branch_name in config.fish."""
    slug = title.lower().replace("æ", "ae").replace("ø", "o").replace("å", "a")
    slug = re.sub(r"[^a-z0-9]+", "-", slug).strip("-")
    return f"{nr}-{slug}"[:50].rstrip("-")


def cmd_start(args):
    state = load(args.task)
    main_repo = Path.home() / "git" / args.repo
    if args.issue:
        title = subprocess.run(
            ["gh", "issue", "view", args.issue, "--repo", f"{args.owner}/{args.repo}", "--json", "title", "--jq", ".title"],
            check=True, capture_output=True, text=True,
        ).stdout.strip()
        branch = issue_branch_name(args.issue, title)
    elif args.branch:
        branch = args.branch
    else:
        raise SystemExit("start: give --issue or --branch")

    # The same layout as gwn in config.fish. The brief is next to the worktree, not in it.
    case_dir = Path.home() / "git" / "wt" / args.repo / branch.replace("/", "-")
    worktree = case_dir / args.repo
    subprocess.run(["git", "-C", str(main_repo), "fetch", "origin", "main"], check=True)
    if not worktree.exists():
        subprocess.run(
            ["git", "-C", str(main_repo), "worktree", "add", "--no-track", "-b", branch, str(worktree), "origin/main"],
            check=True,
        )
    brief = case_dir / "brief.md"
    shutil.copyfile(args.brief, brief)

    session = hidden(args.task)
    if has_session(session):
        window = tmux("new-window", "-d", "-P", "-F", "#{window_id}", "-t", f"{session}:", "-n", args.id,
                      "-c", str(worktree), "nvim", check=True).strip()
    else:
        window = tmux("new-session", "-d", "-P", "-F", "#{window_id}", "-s", session, "-n", args.id,
                      "-c", str(worktree), "nvim", check=True).strip()
    tag({"window_id": window}, args.task, args.id)
    name = " ".join(p for p in (args.id, f"#{args.issue}" if args.issue else "", args.label) if p)
    claude = ["claude", "--ide", "--permission-mode", args.permission_mode, "-n", name,
              f"Les briefen i {brief} og følg den."]
    # Claude Code on the left and nvim on the right, as _tmux_open_with_agent does.
    # fish -C keeps a shell in the pane when Claude Code stops.
    tmux("split-window", "-hb", "-t", window, "-c", str(worktree),
         "fish", "-C", " ".join(shlex.quote(a) for a in claude), check=True)
    add_sidebar(args.task, window)
    add_subtask(state, {"id": args.id, "label": args.label, "issue": args.issue or "", "worktree": str(worktree)})
    save(state)
    print(f"{args.task}/{args.id}\t{worktree}")


def cmd_list(_args):
    wins = windows()
    for task in tasks():
        state = load(task)
        for s in subtasks(state, resolve(state, wins)):
            active = "*" if s.id == state["active"] else " "
            print("\t".join((f"{active}{task}/{s.id}", s.label, s.agent, s.gate, s.card)))


# Stop hook

CARD = re.compile(r"^#+\s*Kort\b.*$", re.M)


def parse_card(text):
    """Return (gate, line) from the last card in the text, or None."""
    heading = None
    for heading in CARD.finditer(text):
        pass
    if heading is None:
        return None
    body = text[heading.end():]
    status = re.search(r"^\**Status:?\**:?\s*(.+)$", body, re.M)
    gate = status.group(1).strip().split()[0].strip("*.:,").capitalize() if status else ""
    line = re.search(r"^\**Spørsmål:?\**:?\s*\n+\s*(?:\d+\.\s*)?(.+)$", body, re.M)
    if not line:
        line = re.search(r"^\**Gjort:?\**:?\s*(.+)$", body, re.M)
    detail = re.sub(r"[`*\t]", "", line.group(1)).strip() if line else ""
    return gate, detail


def last_turn_text(transcript):
    """Return the text of the assistant messages after the last prompt from the user."""
    texts = []
    for raw in reversed(transcript.read_text(errors="replace").splitlines()):
        try:
            entry = json.loads(raw)
        except ValueError:
            continue
        content = (entry.get("message") or {}).get("content")
        if entry.get("type") == "user" and not entry.get("isMeta"):
            if isinstance(content, str) or any(isinstance(b, dict) and b.get("type") == "text" for b in content or []):
                break
        elif entry.get("type") == "assistant" and isinstance(content, list):
            texts += [b.get("text", "") for b in reversed(content) if isinstance(b, dict) and b.get("type") == "text"]
    return "\n".join(reversed(texts))


def cmd_stop_hook(_args):
    pane = os.environ.get("TMUX_PANE")
    if not pane:
        return
    window, _, task = tmux("display-message", "-p", "-t", pane, "#{window_id}\t#{@sak_task}").strip().partition("\t")
    if not task:
        return
    try:
        data = json.load(sys.stdin)
    except ValueError:
        return
    text = data.get("last_assistant_message") or ""
    if not text and data.get("transcript_path"):
        text = last_turn_text(Path(data["transcript_path"]))
    gate, detail = parse_card(text) or ("", "Svarte uten kort")
    tmux("set-option", "-w", "-t", window, "@sak_gate", gate, ";", "set-option", "-w", "-t", window, "@sak_card", detail)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("open", help="make the current window the tab of a task and start the sidebar")
    p.add_argument("task", help="task key, for example sarbarheter")
    p.add_argument("--label", default="hovedøkt", help="name of subtask 0, the window you are in")
    p.add_argument("--pane", help="a pane in the window; default $TMUX_PANE")
    p.set_defaults(func=cmd_open)

    p = sub.add_parser("start", help="make a worktree and a subtask window, and start Claude Code")
    p.add_argument("--task", required=True)
    p.add_argument("--id", required=True, help="subtask id and priority, for example A")
    p.add_argument("--label", required=True, help="short name for the sidebar")
    p.add_argument("--issue", help="issue number; the branch name comes from the title")
    p.add_argument("--branch", help="branch name, if the subtask has no issue")
    p.add_argument("--brief", required=True, help="markdown file with the task for Claude Code")
    p.add_argument("--repo", default="awl-monorepo")
    p.add_argument("--owner", default="sparebank1utvikling")
    p.add_argument("--permission-mode", default="acceptEdits")
    p.set_defaults(func=cmd_start)

    p = sub.add_parser("adopt", help="move an existing window into a task as a subtask")
    p.add_argument("--task", required=True)
    p.add_argument("--id", required=True)
    p.add_argument("--label", required=True)
    p.add_argument("--issue")
    p.add_argument("--window", required=True, help="tmux target of the window")
    p.set_defaults(func=cmd_adopt)

    p = sub.add_parser("select", help="show a subtask in the tab")
    p.add_argument("task")
    p.add_argument("id")
    p.add_argument("--focus", action="store_true", help="move the focus to Claude Code")
    p.set_defaults(func=cmd_select)

    p = sub.add_parser("sidebar", help="move the focus to the sidebar, and start it if it is not there")
    p.add_argument("--window", required=True, help="tmux window id, #{window_id}")
    p.set_defaults(func=cmd_sidebar)

    p = sub.add_parser("next", help="show the next subtask that waits for you")
    p.add_argument("--client", required=True, help="tmux client name, #{client_name}")
    p.set_defaults(func=cmd_next)

    sub.add_parser("list", help="print the subtasks").set_defaults(func=cmd_list)
    sub.add_parser("stop-hook", help="Claude Code Stop hook").set_defaults(func=cmd_stop_hook)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        raise SystemExit(130)
