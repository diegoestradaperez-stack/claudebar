# ClaudeBar

Claude Code on your MacBook Pro Touch Bar: watch what Claude is doing live, fire
any slash command with one tap, and keep an eye on context and token usage —
fronted by **Clawd**, the mascot from the Claude Code splash screen, animated
with the same poses and the same 60 ms beat.

![ClaudeBar commands tab](docs/touchbar-commands.png)

No Xcode, no BetterTouchTool, no MTMR. One `clang` build, one `.app`.

---

## What it does

**Clawd reacts to the session.** He hops with his arms up and puffs `·` / `~`
while a tool is running, glances left and right while the model is thinking,
sits still when the turn is over, and dozes off with a `z` when nothing is
running.

![Clawd poses](docs/clawd-poses.png)

**Live activity.** The label next to Clawd names the tool currently running and
its argument — `Bash: npm test`, `Read: CBUsage.m`, `Task: audit deps` — read
straight from the active session's transcript. Once the turn ends it shows the
session's title instead: Claude Code's own AI title where there is one, falling
back to the working folder. It deliberately ignores `name` when the registry
marks it `nameSource: "derived"`, since those are folder slugs like
`claude-code-c5` that say nothing about the session.

**Every slash command one tap away.** The strip lists built-in commands plus
anything discovered in `~/.claude/commands`, the project's `.claude/commands`,
and installed plugins. Favourites come first, then whatever you use most.

**Skills get their own tab**, so ~40 skill bundles don't bury `/compact`.

![Skills tab](docs/touchbar-skills.png)

**Usage at a glance.** Context size for the live session, today's token total
and cost, and rolling 5-hour / weekly totals.

![Usage tab](docs/touchbar-usage.png)

---

## Honesty about the numbers

Two things ClaudeBar deliberately refuses to make up:

**Context percentage.** It is shown only for models with a published context
window (Opus 4.8/4.7/4.6 and Sonnet 5/4.6 at 1M, Haiku 4.5 at 200K). For any
other model — including whatever your CLI is currently running — it shows the
raw prompt token count instead of a percentage against an invented denominator.
Add a `models` entry in the config to opt a model into percentages.

**Plan limits.** Your real plan utilisation lives server-side; `/usage` fetches
it live and nothing on disk caches it. So the rolling windows ship with **no
budget** and display real weighted token totals (`5h 8.75M · wk 12.1M`). Set
`fiveHourBudget` / `weeklyBudget` in the config — calibrated against `/usage` —
and those turn into percentages. An early build shipped a guessed budget and
cheerfully reported `5h 402%`, which is exactly the failure mode this avoids.

**Cost** is estimated from published per-MTok pricing, weighting cache reads at
0.1× and cache writes at 1.25×. Models with no published pricing contribute
nothing and the total renders as `—` rather than `$0.00`.

---

## Requirements

- A MacBook Pro **with a physical Touch Bar** (2016–2021)
- macOS 10.14+ — developed and verified on **macOS 15.7.9**
- Xcode **Command Line Tools** (`xcode-select --install`). Full Xcode not needed.

## Install

```sh
git clone https://github.com/diegoestradaperez-stack/claudebar.git
cd claudebar
./build.sh
open build/ClaudeBar.app
```

On first launch macOS asks for **Accessibility** permission — ClaudeBar needs it
to type a command into your terminal. Grant it in
System Settings › Privacy & Security › Accessibility, then relaunch.

To start it at login, add `build/ClaudeBar.app` to
System Settings › General › Login Items.

## Using it

ClaudeBar takes over the Touch Bar on launch. Tap the **Clawd button in the
Control Strip** to collapse or reopen it, or the mascot on the right to
collapse. Set `"autoExpand": false` to keep the normal Control Strip and open
ClaudeBar only on demand.

Tapping a command **types it into whatever app has keyboard focus and stops
there**, leaving the cursor after a trailing space so you can add arguments.
Nothing is submitted unless you set `submitOnTap`.

A menu-bar item offers Toggle Touch Bar, Reload Commands, Open config.json, and
Accessibility Settings.

## Configuration

`~/.claudebar/config.json`, created on first run:

| Key | Default | Meaning |
|---|---|---|
| `autoExpand` | `true` | Take over the whole Touch Bar on launch |
| `submitOnTap` | `false` | Press Return after inserting a command |
| `trailingSpace` | `true` | Append a space so arguments can follow |
| `fiveHourBudget` | `0` | `0` shows raw weighted tokens; a value shows a % |
| `weeklyBudget` | `0` | Same, for the 7-day window |
| `favorites` | `[…]` | Commands pinned to the front |
| `extraCommands` | `[]` | Extra names to offer |
| `hiddenCommands` | `[]` | Names to hide |
| `models` | `{…}` | Per-model `contextWindow` / `inputPerMTok` / `outputPerMTok` |

Reload it from the menu-bar item without restarting.

## How it works

ClaudeBar reads only local files; it makes no network calls.

- **Sessions** — `~/.claude/sessions/*.json` gives each running CLI's pid, cwd
  and session id. A session counts as live when `kill(pid, 0)` succeeds.
- **Transcripts** — `~/.claude/projects/*/<sessionId>.jsonl`. The scanner keeps a
  byte offset per file and parses only what was appended, so a 13 MB transcript
  is read once and then costs nothing (0.5 s cold, ~5 ms per refresh here).
- **Touch Bar** — a persistent Control Strip entry via the private
  `DFRFoundation` calls `DFRElementSetControlStripPresenceForIdentifier` and
  `+[NSTouchBarItem addSystemTrayItem:]`, the same approach Pock and MTMR use.
  Every selector is checked at runtime; if a future macOS drops them, ClaudeBar
  logs it and runs as a menu-bar item instead of crashing.
- **Typing** — `CGEventKeyboardSetUnicodeString` posted to the HID event tap.

### Clawd

The sprite table, frame interval and sequences are transcribed from the Claude
Code CLI so the animation matches the terminal. The glyphs are **not drawn as
text** — each block element is decoded to its four quadrants and filled as
rectangles, because rendering them as a tiny font produces a distorted mess.
Cells are 4x8pt, twice as tall as wide, matching a terminal character cell;
square cells make Clawd look squat. The gaps in `▛` / `▜` / `▙` / `▟` are his
eyes, and swapping which corner is missing is what moves his gaze:

```
default:    r1L " ▐"  r1E "▛███▜"  r1R "▌"   r2L "▝▜"  r2R "▛▘"
look-left:            r1E "▟███▟"
look-right:           r1E "▙███▙"
arms-up:    r1L "▗▟"  r1E "▛███▜"  r1R "▙▖"  r2L " ▜"  r2R "▛ "
feet: ▘▘ ▝▝     frame interval: 60 ms     poof marks: · ~
```

The hop bounces half a text row rather than a full one, because a full row
overflows the Touch Bar's 30 pt height.

## Development

```sh
./build.sh                  # builds the .app and the self-tests
./build/claudebar-selftest  # 89 assertions, incl. a pass over your real data
```

The logic layer (usage maths, JSONL parsing, formatting, command ordering) has
no AppKit dependency and is covered by the self-tests. The suite finishes with a
live pass over this machine's transcripts, reporting scan timing, per-model
sample counts and whether every running session resolves to a transcript.

Two verification aids:

```sh
# Render every Clawd pose and frame to a sprite sheet
clang -fobjc-arc -framework AppKit src/CBModels.m src/CBMascotView.m \
    tools/mascot_preview.m -o build/mascot-preview
./build/mascot-preview build/clawd-sheet.png

# Open straight onto a tab, and verify the typing path without a physical tap
CLAUDEBAR_START_TAB=usage ./build/ClaudeBar.app/Contents/MacOS/ClaudeBar
CLAUDEBAR_SELFTEST_TYPE="/code-review " ./build/ClaudeBar.app/Contents/MacOS/ClaudeBar
```

`screencapture -b -x out.png` captures the Touch Bar itself — that's how the
screenshots above were made.

## Caveats

- The Control Strip API is private. It works on macOS 15.7.9 and has worked for
  years in Pock/MTMR, but Apple could change it.
- Taking over the Touch Bar replaces the normal Control Strip (brightness,
  volume). Set `autoExpand: false` if you'd rather keep it.
- Accessibility permission is bound to the signed binary, so `build.sh`
  ad-hoc-signs the app; a rebuild keeps the existing grant.
- Transcript format is undocumented and could change between CLI versions. The
  parser skips anything it doesn't recognise rather than failing.

## License

MIT — see [LICENSE](LICENSE).

Not affiliated with Anthropic. Clawd and the Claude mark belong to Anthropic;
the sprite is reproduced here so the mascot looks right on the Touch Bar.
