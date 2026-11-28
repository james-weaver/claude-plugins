#!/usr/bin/env bash
# Vibecheck: rate one message and update the session's meter.
# Called in the background by hook.sh:  score.sh <session_id> <message>
export VIBECHECK_SCORING=1   # stops the nested claude -p re-running the hook

session=$1
message=$2          # hook.sh already skips anything over its MAX_CHARS
DIR="${VIBECHECK_DIR:-$HOME/.claude/vibecheck}"
mkdir -p "$DIR/state"
state="$DIR/state/$session.json"
lock="$state.lock"
log="$DIR/errors.log"
. "$(dirname "$0")/lib.sh"

fail() {   # log why a rating failed and exit non-zero
  # Append and trim under one log-wide lock, so scorers in other sessions
  # can't lose each other's lines. If the lock is busy, the line is dropped.
  ( exec 7>>"$log.lock" && flock_fd 7 2 || exit
    printf '%s %s: %s\n' "$(date '+%F %T')" "$session" "$1" >>"$log"
    if [ "$(wc -l <"$log")" -gt 400 ]; then
      tmp=$(mktemp "$log.XXXXXX") && tail -n 200 "$log" >"$tmp" && mv "$tmp" "$log"
    fi )
  exit 1
}

# hook.sh hands over the session's busy lock on fd 9. When run directly
# (try.sh), take it here; either way the kernel releases it when this exits.
if [ -z "${VIBECHECK_BUSY_HELD:-}" ]; then
  clear_legacy_marker "$state.busy"
  exec 9>>"$state.busy" && flock_fd 9 || fail "a rating is already in flight for this session"
fi

# Tuning
FILL_PER_POINT=6    # a rating of 7 adds 42%
KEEP=0.8            # each message keeps 80% of the existing meter
IDLE_DRAIN=1        # % lost per idle minute

# Recent messages give the model context: "as I said" lands harder the third time.
history=$(jq -ec '.history // []' "$state" 2>/dev/null) || history="[]"
context=$(jq -r 'if length == 0 then "(none)" else map("- " + .) | join("\n") end' <<<"$history")

system='You measure bad vibes in messages a developer sends to their AI coding assistant: sarcasm, passive aggression and open hostility all count equally.
Rate ONLY the latest message, from 0 to 10:
0 = neutral or friendly, including blunt or terse instructions ("no, use X instead", "that is wrong")
3 = mildly exasperated ("again?", "as I said", "come on")
6 = clearly sarcastic, passive aggressive or irritated at the assistant ("oh great, another bug", "per my last message", "why would you do that")
8 = heavy mock praise or direct insults ("wow, real genius move", "you are useless")
10 = contemptuous or abusive, sarcastic or not ("brilliant, you have outdone yourself in uselessness", "you are a worthless pile of garbage")
Not bad vibes: bluntness, typos, and swearing at a situation ("this f***ing build"). Bad vibes: mock praise, pointed restatements, rhetorical questions aimed at the assistant, fake politeness, insults, name-calling and swearing at the assistant.
Reply with the integer only.'

user_msg="Earlier messages (context only):
$context

Latest message:
$message"

# env -u CLAUDECODE: some Claude Code versions refuse to start inside another session.
errfile=$(mktemp "${TMPDIR:-/tmp}/vibecheck.XXXXXX")
out=$(perl -e 'alarm shift; exec @ARGV' 30 env -u CLAUDECODE claude -p --model haiku --tools "" --strict-mcp-config \
  --no-session-persistence --disable-slash-commands --max-budget-usd 0.01 \
  --system-prompt "$system" "$user_msg" 2>"$errfile" 9>&-)   # claude must not hold the busy lock
status=$?
err=$(head -c 300 "$errfile" | tr '\n' ' '); rm -f "$errfile"
[ "$status" -eq 0 ] || fail "claude -p exited $status: $err"
# Accept only a bare integer 0-10, so digits in an error message never count.
[[ $out =~ ^[[:space:]]*0*([0-9]|10)[[:space:]]*$ ]] || fail "unexpected reply: $(head -c 200 <<<"$out" | tr '\n' ' ')"
rating=${BASH_REMATCH[1]}

# Lock so two writers (another rating, or hook.sh's reset) can't clobber each other.
clear_legacy_marker "$lock"
exec 8>>"$lock" && flock_fd 8 5 || fail "state is locked by another writer"

# Start from {} if the state is missing, empty or corrupt (e.g. a scorer was
# killed while creating it), or the meter would stay stuck on it forever.
jq -e 'type == "object"' "$state" >/dev/null 2>&1 || echo '{}' >"$state"
update_state "$state" --argjson r "$rating" --arg msg "$message" --argjson now "$(date +%s)" \
   --argjson fill "$FILL_PER_POINT" --argjson keep "$KEEP" --argjson drain "$IDLE_DRAIN" '
  (.meter // 0) as $m
  | (if .updated then (($now - .updated) / 60 * $drain) else 0 end) as $idle
  | ([($m - $idle), 0] | max) as $rested
  | .meter = ([($rested * $keep + $r * $fill), 100] | min | . * 10 | round / 10)
  | .last = $r
  | .updated = $now
  | .history = ((.history // []) + [$msg[0:400]] | .[-3:])
' || fail "could not update state"
