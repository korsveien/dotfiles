#!/usr/bin/env bash
# UserPromptSubmit hook. If the full prompt is a morning greeting, tell
# Claude to run the skill `morning`. All other prompts pass through.
set -euo pipefail

prompt=$(jq -r '.prompt // ""' | jq -Rr 'ascii_downcase | gsub("[^a-zæøå ]"; "") | gsub("\\s+"; " ") | ltrimstr(" ") | rtrimstr(" ")')

case "$prompt" in
start | "god morgen" | godmorgen | ohayou | ohayo)
	jq -n '{hookSpecificOutput: {hookEventName: "UserPromptSubmit", additionalContext: "The prompt is a morning greeting. Invoke the skill `morning` now, before you do anything else."}}'
	;;
esac
