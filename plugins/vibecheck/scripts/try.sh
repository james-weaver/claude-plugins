#!/usr/bin/env bash
# Vibecheck: rate messages without sending them to Claude.
#   try.sh "oh great, another bug" "per my last message"
# Each message is rated in turn on a throwaway meter, so you can watch it build.
# Uses one Haiku call per message (not counted towards the daily limit).
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
DATA="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"
session="try-$$"
state="$DATA/state/$session.json"
trap 'rm -f "$state" "$state.busy"; rmdir "$state.lock" 2>/dev/null' EXIT

[ $# -eq 0 ] && { echo "usage: $0 \"message\" [\"message\" ...]"; exit 1; }
for msg in "$@"; do
  bash "$SCRIPTS/score.sh" "$session" "$msg"
  [ -f "$state" ] || { echo "rating failed (is \`claude\` signed in?)"; exit 1; }
  printf '%2s/10  %s  %s\n' "$(jq -r '.last // "?"' "$state")" \
    "$(jq -nc --arg s "$session" '{session_id: $s}' | bash "$SCRIPTS/segment.sh")" "$msg"
done
