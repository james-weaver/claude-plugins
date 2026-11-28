# vibecheck

A meter for your own tone in Claude Code.

Every message you send is rated 0–10 by Haiku for sarcasm, passive aggression
and hostility. The ratings fill a meter in your status line:

```
░░░░░░░░ good vibes          green
▓▓▓▓░░░░ so-so vibes         amber
▓▓▓▓▓▓░░ bad vibes           red
▓▓▓▓▓▓▓▓ cup of tea vibes ☕  red
```

When it fills up, your next message still goes through, but you see
**"☕ Vibe check failed. Maybe time for a cup of tea?"** and Claude is asked to
answer normally, own any mistake, and suggest a break in one line. Then the
meter resets.

Keyword lists can't do this. "so you've decided to imagine a conversation,
great" has no rude words in it, but it isn't a happy message either.

## How it works

- **Rated by a model, not keywords.** A `UserPromptSubmit` hook passes your
  message (plus your previous three, for context) to `claude -p --model haiku`
  using your existing Claude Code login. No API key needed.
- **Never slows you down.** Rating happens in the background; your message is
  sent straight away. The meter updates a second or two later.
- **Cools off.** Each message keeps 80% of the existing meter, and it drains 1%
  per idle minute, so one sharp message in a long session won't trip it.
- **Ignores what isn't you.** Slash commands are skipped, and pasted text is
  stripped out before rating, so only what you typed is rated.

## Cost and limits

A rating is roughly 900–2,600 input tokens and 1 output token: around
$0.00001–$0.0002 each at Haiku API prices, or a negligible share of your plan's
usage if you're signed in with a Claude account. Guards, all checked before any
call is made:

| Guard | Default |
|---|---|
| Calls per day, across all sessions | 150 (`VIBECHECK_DAILY_LIMIT`) |
| Skip messages longer than | 500 characters (`VIBECHECK_MAX_CHARS`) |
| Skip messages shorter than | 4 characters ("ok", "y") |
| Ratings in flight per session | 1 (extra messages are skipped) |
| Budget per call | $0.01 (`--max-budget-usd`) |
| Timeout per call | 30 seconds |
| Off switch | `touch ~/.claude/vibecheck/off` (remove the file to switch back on) |
| Failed ratings | logged to `~/.claude/vibecheck/errors.log` |
| Meter looks stuck | `scripts/status.sh [session-id-prefix]` shows every session's meter, last rating, any rating in flight and recent failures |
| Debug | `VIBECHECK_DEBUG=1` logs each raw prompt to `~/.claude/vibecheck/debug.log` |

## Privacy

Every message you type that passes the guards above is sent to Haiku, through
your own Claude Code login, to be rated. The last three rated messages for each
session are kept in `~/.claude/vibecheck/state/` as context for the next
rating. Nothing is sent anywhere else.

## Install

```
/plugin marketplace add james-weaver/claude-plugins
/plugin install vibecheck@james-weaver
```

Needs `jq`, `perl` (included in macOS) and `claude` on your `PATH`.

### Add the meter to your status line

Plugins can't set your status line, so add the segment to your own status line
script. The plugin keeps a stable link to it at `~/.claude/vibecheck/segment.sh`,
created the first time the hook runs:

```bash
input=$(cat)
# ... your existing status line ...
vibes=$(~/.claude/vibecheck/segment.sh <<<"$input" 2>/dev/null)
[ -n "$vibes" ] && line+="  ·  $vibes"
printf '%s' "$line"
```

If you don't have a status line yet, this is enough on its own:

```json
"statusLine": { "type": "command", "command": "~/.claude/vibecheck/segment.sh" }
```

## Try it without sending anything

```sh
~/.claude/plugins/cache/james-weaver/vibecheck/*/scripts/try.sh \
  "can you add a test for this" \
  "honestly, did you even read the file?" \
  "wow. truly groundbreaking work, breaking the build twice"
```

```
 0/10  ░░░░░░░░ good vibes   can you add a test for this
 6/10  ▓▓░░░░░░ good vibes   honestly, did you even read the file?
 6/10  ▓▓▓▓▓░░░ so-so vibes  wow. truly groundbreaking work, breaking the build twice
```

Each message is rated on a throwaway meter, so your real sessions aren't
touched. Tuning knobs (how fast it fills and cools) are at the top of
`scripts/score.sh`; the rating instructions are just below them.
