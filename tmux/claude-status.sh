#!/bin/sh
# Writes the state of the Claude Code session in this pane to the tmux window
# option @agent_status. tmux.conf shows the state in the tab.
# Claude Code hooks in ~/.claude/settings.json call this script.
#
# Usage: claude-status.sh working|waiting|done|error|clear|tool|spin
#   tool: read the PreToolUse JSON on stdin. A tool that asks the user a
#         question sets "waiting". All other tools set "working".
#   spin: animate the global option @agent_frame while a window is "working".
#         "working" starts it in the background. It stops when no window is
#         "working".
#
# The Stop hook does not run when the user interrupts Claude Code with Esc.
# While Claude Code works, it shows a line with the elapsed time above the
# prompt, for example "● Swooping… (4m 57s · ↓ 22.2k tokens)". Older versions
# show "esc to interrupt" in the footer. The spinner clears "working" when the
# bottom of the pane in @agent_pane shows neither in two checks after each other.
SPINNER_LINE='^[^ ]+ [A-Za-z]+… \(([0-9]+h )?([0-9]+m )?[0-9]+s'

shows_working() {
  bottom=$(tmux capture-pane -p -t "$1" 2>/dev/null | grep -v '^[[:space:]]*$' | tail -n 15)
  printf '%s\n' "$bottom" | grep -Eq "$SPINNER_LINE" ||
    printf '%s\n' "$bottom" | tail -n 3 | grep -q 'esc to interrupt'
}

FRAMES='· ✢ ✳ ✶ ✻ ✽ ✻ ✶ ✳ ✢'
LOCK="${TMPDIR:-/tmp}/tmux-agent-spinner-$(id -u)"

any_working() {
  tmux list-windows -a -F '#{@agent_status}' 2>/dev/null | grep -qx working
}

clear_interrupted() {
  tmux list-windows -a -F '#{window_id} #{@agent_status} #{@agent_pane} #{@agent_miss}' 2>/dev/null |
    while read -r window status pane miss; do
      # Windows without @agent_pane (for example opencode) are not checked.
      [ "$status" = working ] && [ -n "$pane" ] || continue
      if shows_working "$pane"; then
        [ -n "$miss" ] && tmux set-option -w -u -t "$window" @agent_miss 2>/dev/null
      elif [ -n "$miss" ]; then
        tmux set-option -w -u -t "$window" @agent_status \; \
          set-option -w -u -t "$window" @agent_miss 2>/dev/null
      else
        tmux set-option -w -t "$window" @agent_miss 1 2>/dev/null
      fi
    done
}

spin() {
  # Only one spinner runs. A lock from a process that no longer runs is stale.
  if ! mkdir "$LOCK" 2>/dev/null; then
    pid=$(cat "$LOCK/pid" 2>/dev/null)
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && exit 0
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || exit 0
  fi
  echo $$ >"$LOCK/pid"
  trap 'rm -rf "$LOCK"' EXIT INT TERM

  while any_working; do
    clear_interrupted
    clients=$(tmux list-clients -F '#{client_name}' 2>/dev/null)
    for frame in $FRAMES; do
      # One tmux call per frame: set the frame and redraw the status line of each client.
      set -- set-option -g @agent_frame "$frame"
      for client in $clients; do
        set -- "$@" \; refresh-client -S -t "$client"
      done
      tmux "$@" 2>/dev/null
      sleep 0.12
    done
  done
  tmux set-option -g @agent_frame '✻' 2>/dev/null
}

# A background session (claude --bg) runs under the Claude daemon, not in a
# pane, so it has no TMUX_PANE. The pane that shows the session has the name of
# the session in its title, with or without a glyph in front, for example
# "✳ sb1u-panel config". The name is in ~/.claude/jobs/<id>/state.json, where
# <id> is the first part of the session ID. If more panes have the name, the
# first pane gets the status.
job_pane() {
  id=$(printf '%s' "$input" | sed -n 's/.*"session_id": *"\([^"]*\)".*/\1/p' | head -n 1)
  [ -n "$id" ] || return 0
  name=$(plutil -extract name raw -o - "$HOME/.claude/jobs/${id%%-*}/state.json" 2>/dev/null)
  [ -n "$name" ] || return 0
  tmux list-panes -a -F '#{pane_id} #{pane_title}' 2>/dev/null |
    while read -r pane title; do
      if [ "$title" = "$name" ] || [ "${title#* }" = "$name" ]; then
        echo "$pane"
        break
      fi
    done
}

state=$1
if [ "$state" = spin ]; then
  spin
  exit 0
fi

# Each hook sends JSON on stdin.
[ -t 0 ] || input=$(cat)

[ -n "$TMUX_PANE" ] || TMUX_PANE=$(job_pane)
[ -n "$TMUX_PANE" ] || exit 0

if [ "$state" = tool ]; then
  if printf '%s' "$input" | grep -Eq '"tool_name": *"(AskUserQuestion|ExitPlanMode)"'; then
    state=waiting
  else
    state=working
  fi
fi

if [ "$state" = clear ]; then
  tmux set-option -w -u -t "$TMUX_PANE" @agent_status \; \
    set-option -w -u -t "$TMUX_PANE" @agent_pane \; \
    set-option -w -u -t "$TMUX_PANE" @agent_miss 2>/dev/null
else
  tmux set-option -w -t "$TMUX_PANE" @agent_status "$state" \; \
    set-option -w -t "$TMUX_PANE" @agent_pane "$TMUX_PANE" \; \
    set-option -w -u -t "$TMUX_PANE" @agent_miss 2>/dev/null
fi

if [ "$state" = working ] && [ ! -d "$LOCK" ]; then
  nohup "$0" spin </dev/null >/dev/null 2>&1 &
fi
exit 0
