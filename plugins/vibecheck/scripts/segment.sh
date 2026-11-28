#!/usr/bin/env bash
# Vibecheck: status line segment. Prints e.g. "▓▓▓░░░░░ so-so vibes" in colour,
# An empty "good vibes" meter shows until the session's first rating.
#
# Takes Claude Code's status line JSON on stdin (it needs .session_id).
# The hook keeps a stable link to this file at ~/.claude/vibecheck/segment.sh,
# so from your own status line script:
#
#   vibes=$(~/.claude/vibecheck/segment.sh <<<"$input" 2>/dev/null)
#   [ -n "$vibes" ] && line+="  ·  $vibes"
DATA="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"

session=$(jq -r '.session_id // empty' 2>/dev/null)
state="$DATA/state/$session.json"
[ -n "$session" ] || exit 0

meter=0
[ -f "$state" ] && meter=$(jq -er '.meter // 0 | floor' "$state" 2>/dev/null) || meter=0
filled=$(( meter * 8 / 100 )); bar=""
for i in 1 2 3 4 5 6 7 8; do [ "$i" -le "$filled" ] && bar+="▓" || bar+="░"; done
if   [ "$meter" -ge 100 ]; then color=31; mood="cup of tea vibes ☕"  # red
elif [ "$meter" -ge 80 ];  then color=31; mood="bad vibes"           # red
elif [ "$meter" -ge 40 ];  then color=33; mood="so-so vibes"         # amber
else                            color=32; mood="good vibes"; fi      # green
printf '\033[%sm%s %s\033[0m' "$color" "$bar" "$mood"
