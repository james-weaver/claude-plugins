#!/usr/bin/env bash
# Vibecheck: show what every session's meter is doing, to debug one that seems stuck.
#   status.sh            all sessions, most recently rated first
#   status.sh 31fe34ae   only sessions whose ID starts with this
# Read-only: it never calls Haiku or changes any state.
DATA="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"
STATE="$DATA/state"
prefix=${1:-}
now=$(date +%s)
. "$(dirname "$0")/lib.sh"

# Global switches first: these stop rating in every session.
[ -e "$DATA/off" ] && echo "OFF: $DATA/off exists, so nothing is being rated"
limit=${VIBECHECK_DAILY_LIMIT:-150}
calls=$(cat "$DATA/calls-$(date +%Y-%m-%d)" 2>/dev/null || echo 0)
echo "Calls today: $calls/$limit$([ "$calls" -ge "$limit" ] && echo '  (limit reached, rating paused until tomorrow)')"
echo

# A session can have markers but no state file yet (its first rating is in
# flight, or failed), so find sessions through all three files.
shopt -s nullglob
sessions=$(for f in "$STATE/$prefix"*.json "$STATE/$prefix"*.json.busy "$STATE/$prefix"*.json.lock; do
  f=${f##*/}; echo "${f%%.json*}"; done | sort -u)
if [ -z "$sessions" ]; then
  echo "No sessions${prefix:+ matching $prefix} have been rated yet."
else
  printf '%-10s %6s %5s %12s  %s\n' SESSION METER LAST RATED NOW
  while read -r s; do
    f="$STATE/$s.json"
    if [ -f "$f" ]; then
      row=$(jq -er --argjson now "$now" '[
          (.meter // 0),
          (.last // "-"),
          (if .updated then "\((($now - .updated) / 60) | floor)m ago" else "never" end),
          (.updated // 0)
        ] | @tsv' "$f" 2>/dev/null) || row=$'?\t?\tunreadable\t0'
    else
      row=$'-\t-\tnever\t0'
    fi
    IFS=$'\t' read -r meter last rated updated <<<"$row"
    activity=""
    is_locked "$f.busy" && activity+="rating in flight  "
    is_locked "$f.lock" && activity+="writing state  "
    for m in busy lock; do
      [ -d "$f.$m" ] && activity+="old-style $m marker (removed on next message)  "
    done
    printf '%s\t%-10s %6s %5s %12s  %s\n' "$updated" "${s:0:8}" "$meter" "$last" "$rated" "$activity"
  done <<<"$sessions" | sort -rn | cut -f2-
fi

if [ -s "$DATA/errors.log" ]; then
  echo
  echo "Recent failures ($DATA/errors.log):"
  if [ -n "$prefix" ]; then grep " $prefix" "$DATA/errors.log" | tail -n 5; else tail -n 5 "$DATA/errors.log"; fi
fi
