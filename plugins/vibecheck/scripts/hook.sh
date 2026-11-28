#!/usr/bin/env bash
# Vibecheck: UserPromptSubmit hook.
#
# Each message you send is rated 0-10 for sarcasm, passive aggression and
# hostility by Haiku in the background, so you never wait on it. Ratings fill a
# per-session meter that cools off with calm messages and idle time. When the
# meter is full, your next message still goes through, but you get a ☕ notice
# and Claude is asked to suggest a tea break in its reply. The meter then resets.
#
# State lives in $VIBECHECK_DIR (default ~/.claude/vibecheck), outside the
# plugin, so a status line can read it: see segment.sh.

# The background scorer runs `claude -p`, which would fire this hook again.
[ -n "${VIBECHECK_SCORING:-}" ] && exit 0
command -v jq >/dev/null || exit 0

SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
DATA="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"
mkdir -p "$DATA/state"

# Keep a stable path to the status line segment (the plugin's own path changes
# with every update).
[ "$(readlink "$DATA/segment.sh" 2>/dev/null)" = "$SCRIPTS/segment.sh" ] ||
  ln -sfn "$SCRIPTS/segment.sh" "$DATA/segment.sh"

. "$SCRIPTS/lib.sh"

input=$(cat)
session=$(jq -r '.session_id // empty' <<<"$input")
prompt=$(jq -r '.prompt // empty' <<<"$input")
[ -z "$session" ] && exit 0
state="$DATA/state/$session.json"

[ -e "$DATA/off" ] && exit 0                # off switch: touch ~/.claude/vibecheck/off

# Debug: VIBECHECK_DEBUG=1 logs each raw prompt, e.g. to check how pastes arrive.
[ -n "${VIBECHECK_DEBUG:-}" ] && jq -c '{at: (now | todate), prompt}' <<<"$input" >>"$DATA/debug.log"

# Ignore slash commands; they're not you talking.
[[ "$prompt" == /* ]] && exit 0

# Full meter: let the message through, reset, and suggest tea (to you and to Claude).
is_full() { [ -f "$state" ] && [ "$(jq -r '(.meter // 0) >= 100' "$state" 2>/dev/null)" = "true" ]; }
if is_full; then
  clear_legacy_marker "$state.lock"
  exec 8>>"$state.lock"
  # Recheck under the lock: an overlapping hook may have reset it already.
  if flock_fd 8 5 && is_full; then
    update_state "$state" '.meter = 0 | .last = null | .history = [] | .teas = ((.teas // 0) + 1)'
    exec 8>&-
    jq -n '{
      systemMessage: "☕ Vibe check failed. Maybe time for a cup of tea?",
      hookSpecificOutput: {
        hookEventName: "UserPromptSubmit",
        additionalContext: "The user has the vibecheck plugin installed, a playful meter that tracks how sarcastic, passive aggressive or hostile their recent messages have been. It just hit bad vibes. Answer their message normally, and if you got something wrong, own it plainly. Then, in one short, warm, non-preachy line, suggest they step away and make a cup of tea. Do not lecture about tone."
      }
    }'
    exit 0
  fi
  exec 8>&-   # someone else reset it (or the lock timed out): carry on as normal
fi

# ---- Spending guards: every check below is free; only score.sh costs tokens.
DAILY_LIMIT=${VIBECHECK_DAILY_LIMIT:-150}   # Haiku calls per day, across all sessions
MIN_CHARS=4                                 # skip "y", "ok", "go"
MAX_CHARS=${VIBECHECK_MAX_CHARS:-500}       # skip long messages entirely (logs, code, specs)

# Pasted text isn't your tone: rate only what you typed around it. Handles both
# <pasted_content> blocks and collapsed "[Pasted text #1 +20 lines]" placeholders.
prompt=$(jq -r '.prompt // ""
  | gsub("<pasted_content[^>]*>[\\s\\S]*?</pasted_content[^>]*>"; " [pasted text] ")
  | gsub("\\[Pasted text #[0-9]+[^\\]]*\\]"; " [pasted text] ")
  | gsub("^\\s+|\\s+$"; "")' <<<"$input")
[ "$(sed 's/\[pasted text\]//g; s/[[:space:]]//g' <<<"$prompt")" = "" ] && exit 0   # paste only
[ "${#prompt}" -lt "$MIN_CHARS" ] && exit 0
[ "${#prompt}" -gt "$MAX_CHARS" ] && exit 0

counter="$DATA/calls-$(date +%Y-%m-%d)"
calls=$(cat "$counter" 2>/dev/null || echo 0)
[ "$calls" -ge "$DAILY_LIMIT" ] && exit 0

# One rating in flight per session: hold a lock on $state.busy, and hand it to
# score.sh by letting it inherit fd 9. The kernel releases it when score.sh
# exits, however it exits, so it can never be left stale.
clear_legacy_marker "$state.busy"
exec 9>>"$state.busy" || exit 0
flock_fd 9 || exit 0

echo $((calls + 1)) >"$counter"
find "$DATA" -maxdepth 1 -name 'calls-*' ! -name "${counter##*/}" -delete 2>/dev/null

# Rate this message in the background and let it through immediately.
VIBECHECK_BUSY_HELD=1 nohup bash "$SCRIPTS/score.sh" "$session" "$prompt" >/dev/null 2>&1 &
exit 0
