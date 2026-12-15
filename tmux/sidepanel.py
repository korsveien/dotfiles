#!/usr/bin/env python3
"""Show the subtasks of one task in a tmux pane on the left of the tab.

Usage: sidepanel.py <task>. "saker.py open" starts it.

Keys, when the sidebar has the focus:
  C-j, C-k, j, k, arrows  move the cursor. The tab shows the subtask under
                          the cursor after a short pause.
  l, Enter, C-l           show the subtask and move the focus to Claude Code,
                          the pane on the right
  mouse click             show the subtask
  q                       stop the sidebar

  ▶  the subtask in the tab      ?  waits for you      !  error
  ✻  the agent works             ✓  done
"""

import curses
import locale
import os
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import saker  # noqa: E402

REFRESH_S = 0.4
HIDDEN_REFRESH_S = 2.0  # The sidebars in the hidden session draw less often.
SETTLE_S = 0.15
SYNC_KEY = curses.KEY_F12
PAD_RIGHT = 2  # Empty columns between the text and the pane border.
RED, YELLOW, GREEN = 1, 2, 3
CTRL_J, CTRL_K, CTRL_L, ENTER = 10, 11, 12, 13


def icon(sub, frame):
    if sub.agent == "working":
        return frame, YELLOW
    if sub.agent == "error":
        return "!", RED
    if sub.needs_user:
        return "?", RED
    if sub.gate.lower() == "ferdig":
        return "✓", GREEN
    return " ", 0


def detail(sub):
    if sub.main:
        return ""
    if not sub.window:
        return "Mangler vindu"
    if sub.agent == "working":
        return "Jobber"
    if sub.agent == "waiting":
        return "Godkjenn kommando"
    if sub.gate and sub.card:
        return f"{sub.gate}: {sub.card}"
    return sub.gate or sub.card or "Ikke startet"


def put(scr, y, x, text, attr, width):
    try:
        scr.addnstr(y, x, text, max(width - PAD_RIGHT - x, 0), attr)
    except curses.error:
        pass  # The last cell of the screen cannot take a character.


def draw(scr, state, subs, active, cursor, frame):
    """Draw the subtasks as a tree under the main session.

    Return a map from screen row to subtask id.

      ▶ hovedøkt ✻
        ├─ ? A passord
        │    Review: …
        │
        └─ ✻ B settings
             Jobber
    """
    scr.erase()
    height, width = scr.getmaxyx()
    waiting = sum(s.needs_user for s in subs)
    put(scr, 0, 0, state["tab"], curses.A_BOLD, width)
    put(scr, 1, 0, f"{waiting} venter på deg" if waiting else "Ingen venter", curses.A_DIM, width)
    rows = {}
    y = 3
    children = [s for s in subs if not s.main]
    for sub in subs:
        if y >= height:
            break
        mark, color = icon(sub, frame)
        attr = curses.A_REVERSE if sub.id == cursor else 0
        put(scr, y, 0, "▶" if sub.id == active else " ", 0, width)
        if sub.main:
            put(scr, y, 2, f"{sub.label} ".ljust(width), attr, width)
            if sub.agent == "working":
                put(scr, y, 3 + len(sub.label), frame, curses.color_pair(YELLOW) | attr, width)
            rows[y] = sub.id
            y += 1
            continue
        last = sub is children[-1]
        trunk = " " if last else "│"
        put(scr, y, 2, "└─" if last else "├─", curses.A_DIM, width)
        put(scr, y, 5, mark, (curses.color_pair(color) if color else 0) | attr, width)
        put(scr, y, 6, f" {sub.id} {sub.label}".ljust(width), attr, width)
        put(scr, y + 1, 2, trunk, curses.A_DIM, width)
        put(scr, y + 1, 7, detail(sub), curses.A_DIM, width)
        rows[y] = rows[y + 1] = sub.id
        if not last:
            put(scr, y + 2, 2, trunk, curses.A_DIM, width)
        y += 3
    scr.refresh()
    return rows


def show(task, sub_id, focus_work=False):
    """Show the subtask in the tab. If tmux cannot show it, show the error as a message.

    The sidebar continues to run after an error. The swap moves the window of
    this sidebar to the hidden session, so the keys that came during the swap
    are discarded. Else the hidden sidebar acts on them.
    """
    try:
        saker.select(task, sub_id, focus_work)
    except SystemExit as error:
        saker.tmux("display-message", str(error))
    curses.flushinp()


def run(scr, task):
    pane = os.environ.get("TMUX_PANE", "")
    if pane:
        saker.mark_sidebar(pane, task)
    curses.curs_set(0)
    curses.nonl()  # Enter gives 13 and C-j gives 10.
    curses.use_default_colors()
    curses.init_pair(RED, curses.COLOR_RED, -1)
    curses.init_pair(YELLOW, curses.COLOR_YELLOW, -1)
    curses.init_pair(GREEN, curses.COLOR_GREEN, -1)
    curses.mousemask(curses.BUTTON1_CLICKED | curses.BUTTON1_PRESSED)
    scr.timeout(50)

    cursor = None
    pending_at = None
    last = 0.0
    visible = True
    rows, ids, found, state = {}, [], {}, None
    while True:
        now = time.monotonic()
        if now - last >= (REFRESH_S if visible else HIDDEN_REFRESH_S) or state is None:
            state = saker.load(task)
            found = saker.resolve(state, saker.windows())
            subs = saker.subtasks(state, found)
            ids = [s.id for s in subs]
            session, own = (saker.tmux("display-message", "-p", "-t", pane, "#{session_name}\t#{@sak_id}")
                            .rstrip("\n").split("\t") if pane else ("", ""))
            visible = not session.startswith(saker.HIDDEN_PREFIX)
            # The sidebar is in the tab only together with its own window, so the
            # subtask of its own window is the subtask in the tab.
            active = own if own in found else state["active"]
            # SYNC_KEY sets the cursor to None before this window comes into the tab.
            if cursor not in ids:
                cursor = active
            # Only the sidebar in the tab sets the status of the tab.
            tab = found.get(active)
            status = saker.task_status(subs)
            if visible and tab and status != tab.get("@task_status", ""):
                if status:
                    saker.tmux("set-option", "-w", "-t", tab["window_id"], "@task_status", status)
                else:
                    saker.tmux("set-option", "-w", "-u", "-t", tab["window_id"], "@task_status")
            frame = saker.tmux("show-options", "-gv", "@agent_frame").strip() or "✻"
            rows = draw(scr, state, subs, active, cursor, frame)
            last = now

        if pending_at is not None and now - pending_at >= SETTLE_S:
            pending_at = None
            # A subtask without a window shows "Mangler vindu" and stays out of the tab.
            if cursor in found:
                show(task, cursor)
                state = None
            continue

        key = scr.getch()
        if key == -1:
            continue
        if key == ord("q"):
            return
        if key == SYNC_KEY:
            # saker.select() sends this key before it swaps this window into the tab.
            cursor = None
            state = None
            continue
        if key == curses.KEY_RESIZE:
            state = None
            continue
        if key in (CTRL_J, ord("j"), curses.KEY_DOWN, CTRL_K, ord("k"), curses.KEY_UP) and ids:
            step = 1 if key in (CTRL_J, ord("j"), curses.KEY_DOWN) else -1
            cursor = ids[max(0, min(ids.index(cursor) + step, len(ids) - 1))]
            pending_at = time.monotonic()
            last = 0.0
        elif key in (ord("l"), ENTER, CTRL_L, curses.KEY_ENTER) and cursor in found:
            pending_at = None
            show(task, cursor, focus_work=True)
            state = None
        elif key == curses.KEY_MOUSE:
            try:
                _, _, y, _, _ = curses.getmouse()
            except curses.error:
                continue
            if y in rows:
                cursor = rows[y]
                pending_at = None
                if cursor in found:
                    show(task, cursor)
                state = None


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: sidepanel.py <task>")
    locale.setlocale(locale.LC_ALL, "")
    try:
        curses.wrapper(run, sys.argv[1])
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
