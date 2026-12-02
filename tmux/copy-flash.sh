#!/bin/sh
# Show that a copy worked: flash the copy-mode selection two times, show
# "Copied", then leave copy mode. tmux.conf runs this after copy-pipe-no-clear.
#
# Usage: copy-flash.sh <pane_id> [<client_name>]
#
# tmux applies copy-mode-selection-style when the selection changes, not when
# the option changes. "other-end" two times sets the same selection again.

pane=$1
client=$2
flash='bg=#c4b28a,fg=#181616'

style() {
  if [ -n "$1" ]; then
    tmux set-option -w -t "$pane" copy-mode-selection-style "$1" \; \
      send-keys -X -t "$pane" other-end \; send-keys -X -t "$pane" other-end 2>/dev/null
  else
    tmux set-option -w -u -t "$pane" copy-mode-selection-style \; \
      send-keys -X -t "$pane" other-end \; send-keys -X -t "$pane" other-end 2>/dev/null
  fi
}

[ -n "$client" ] && tmux display-message -c "$client" -d 1000 '✓ Copied' 2>/dev/null
style "$flash"
sleep 0.12
style
sleep 0.08
style "$flash"
sleep 0.12
tmux set-option -w -u -t "$pane" copy-mode-selection-style \; send-keys -X -t "$pane" cancel 2>/dev/null
exit 0
