#!/usr/bin/env bash
# Vibecheck: rate messages without sending them to Claude.
#   try.sh "oh great, another bug" "per my last message"
# Each message is rated in turn on a throwaway meter, so you can watch it build.
# Uses one Haiku call per message (not counted towards the daily limit).
SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
DATA="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"
session="try-$$"
state="$DATA/state/$session.json"
trap 'rm -f "$state" "$state.busy" "$state.lock"' EXIT

[ $# -eq 0 ] && { echo "usage: $0 \"message\" [\"message\" ...]"; exit 1; }
for msg in "$@"; do
  bash "$SCRIPTS/score.sh" "$session" "$msg" || {
    # errors.log is shared with every session, so only read this run's entries.
    reason=$(grep -F " $session: " "$DATA/errors.log" 2>/dev/null | tail -n 1 | cut -d' ' -f4-)
    echo "rating failed: ${reason:-no reason was logged; check that \`claude -p\` works}"; exit 1; }
  printf '%2s/10  %s  %s\n' "$(jq -r '.last // "?"' "$state")" \
    "$(jq -nc --arg s "$session" '{session_id: $s}' | bash "$SCRIPTS/segment.sh")" "$msg"
done
