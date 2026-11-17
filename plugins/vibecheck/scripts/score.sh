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
touch "$state.busy"; trap 'rm -f "$state.busy"' EXIT

# Tuning
FILL_PER_POINT=6    # a rating of 7 adds 42%
KEEP=0.8            # each message keeps 80% of the existing meter
IDLE_DRAIN=1        # % lost per idle minute

# Recent messages give the model context: "as I said" lands harder the third time.
history="[]"
[ -f "$state" ] && history=$(jq -c '.history // []' "$state")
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

rating=$(perl -e 'alarm shift; exec @ARGV' 30 claude -p --model haiku --tools "" --strict-mcp-config \
  --no-session-persistence --disable-slash-commands --max-budget-usd 0.01 \
  --system-prompt "$system" "$user_msg" 2>/dev/null | grep -oE '[0-9]+' | head -1)
[ -z "$rating" ] && exit 0
[ "$rating" -gt 10 ] && rating=10

# Simple lock so two quick messages don't clobber each other.
for _ in $(seq 50); do mkdir "$lock" 2>/dev/null && break; sleep 0.1; done
trap 'rmdir "$lock" 2>/dev/null; rm -f "$state.busy"' EXIT

[ -f "$state" ] || echo '{}' >"$state"
jq --argjson r "$rating" --arg msg "$message" --argjson now "$(date +%s)" \
   --argjson fill "$FILL_PER_POINT" --argjson keep "$KEEP" --argjson drain "$IDLE_DRAIN" '
  (.meter // 0) as $m
  | (if .updated then (($now - .updated) / 60 * $drain) else 0 end) as $idle
  | ([($m - $idle), 0] | max) as $rested
  | .meter = ([($rested * $keep + $r * $fill), 100] | min | . * 10 | round / 10)
  | .last = $r
  | .updated = $now
  | .history = ((.history // []) + [$msg[0:400]] | .[-3:])
' "$state" >"$state.tmp" && mv "$state.tmp" "$state"
