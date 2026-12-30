# Session Pet

**English** · [Türkçe](README.tr.md)

A little pixel friend that lives on your screen. When a Claude Code session finishes, asks you a question or is waiting on you, it pops up a card next to you. Click the card and that session's window comes to the front.

If you run several Claude sessions at once, you no longer have to keep checking which one is done.

![Cards and the pet](docs/preview.png)

![Daily summary, mini pets and speech bubbles](docs/extras.png)

## Features

- **The right name for every session.** Uses the name you gave it with `/rename`, otherwise Claude's own auto-title, otherwise the project folder.
- **Shows the question on the card.** When Claude asks you to pick an option, the question and its choices appear on the card, so you know whether it's worth switching windows.
- **Knows "done" from "waiting for you".** If Claude ends its turn with a question, the card says it's waiting for you and shows the question instead of saying "done". No card while work is still running in the background.
- **Summaries.** Optionally, the card sums up what the session did in 3 or 6 bullet points.
- **Click to jump to the session.** Brings the right tab forward in Terminal.app and iTerm2, and opens the Claude desktop app for sessions running there.
- **Cards stack.** Four sessions finishing at once means four separate cards. A card stays while your mouse is over it.
- **Six personalities:** Direct, Kind, Hype, Chill, Butler and Gremlin.
- **Approve permissions from the pet.** When Claude asks for permission (to run a command, for example), the pet shows a card with the command and four buttons: **Allow**, **Allow for session**, **Deny** and **Ask in Claude**. Turn it off from the menu with **İzinleri buradan onayla**.
  - The pet never approves anything by itself. If you don't click, the card closes after about 2 minutes and Claude asks you in its own dialog as usual. If the pet isn't running, nothing waits at all.
  - **Allow for session** only reuses the permission rule Claude Code itself suggested for that request, and only for the current session. Nothing is written to your settings files. Suggestions to switch to modes such as "bypass permissions" are ignored.
  - Permissions that the Claude app asks for on its own approval card, such as screen control, never go to the pet. They are approved in Claude only.
  - Your answer is passed through a randomly named file that only you can read and that only the waiting hook reads.
- **Turkish and English.** With **Dil / Language** set to **Otomatik** (automatic), each card is written in whatever language Claude is answering in for that session. You can also pin it to Turkish or English. On Turkish cards, Claude's own English notices (like permission requests) are translated.
- **Sounds:** the 14 built-in macOS sounds, or your own files dropped into `~/.claude/pet/sounds`. Pick separate sounds for "done" and "question".
- **Night and day themes.**
- **Does what Claude is doing.** While a session works, the pet acts it out: glasses and a book when Claude reads files, a laptop when it runs a command, a hard hat and hammer when it writes code, binoculars when it searches the web, a thought bubble when it thinks. If a step fails, its eyes turn to ✕ and it sees stars.
- **One mini pet per session.** When two or more sessions run at once, a little one lines up for each, in the same colours its project has in [claude-statusline](https://github.com/PokerFaceErza/claude-statusline). Hover for the name, click to jump there.
- **Goes for trips.** It lives wherever you put it down. Now and then it strolls along the bottom of the screen, climbs windows and walks along their top edge, or puts on its hero suit, fires a grappling hook at the top of the screen and walks upside down under the menu bar. It comes back down with a superhero landing: one knee, one fist, plenty of dust. Then the hook takes it home. If a window it sits on moves, it rides along; if it closes, it drops down.
- **Seasonal outfits.** Santa hat in December, party hat at New Year, sunglasses on summer days, pajamas after midnight. Or pick one from the **Kıyafet** (outfit) menu.
- **Talks.** Click it and it says something, and it greets you once a day.
- **Break reminders.** After 50 minutes at the computer without a pause it suggests some water or a stretch (25, 90 or off in the menu).
- **Evening summary.** After 21:00 a card shows the day's sessions, finished tasks and how long Claude worked. **Bugünün özeti** in the menu shows it any time.
- **It has a life of its own.** While idle it blinks, looks around, walks, waves, dances, sings, thinks (`?`) and sparkles. Its eyes follow your mouse.
- **Tricks.** It pulls out a laptop and codes, lifts weights, sips juice through a straw, listens to music on headphones, drinks coffee and eats pizza, all on its own. You can also ask for any trick from the **Numaralar** (tricks) menu, or turn the idle tricks off there.
- **Head pats.** Move your mouse over its head and it blushes and hearts float up.
- **Reactions.** It throws a confetti party with a party hat when a session finishes. When a question is waiting, a `!` appears over its head and it waves at you. If nothing happens for a while it falls asleep (`z z`) and stretches when you wake it.
- **Drag and drop.** Put it anywhere; its spot is remembered. Its legs wiggle while you carry it. Small, medium or large size.
- **`⌃⌥⌘P`** hides or shows it. It also has a menu bar icon.
- **No permissions, no network.** It needs no Accessibility or Screen Recording access and sends nothing anywhere. To act out the work it reads only the name of the last tool and whether it failed; from windows it reads only their position. Daily counts stay in `~/.claude/pet/stats.json`. Anything that looks like a key or password is masked before it reaches a card.

Click the pet to chat, **right-click** (or double-click) for the menu. The new behaviours can be switched off one by one under **Davranış** (behaviour). The app's menus are in Turkish.

## Install

macOS 13 or later. All you need are the Xcode Command Line Tools (`xcode-select --install`) and `jq`, which most Macs already have.

```bash
git clone https://github.com/PokerFaceErza/session-pet.git
cd session-pet
./install.sh
```

The installer:

1. Builds the app and copies it to `~/Applications/Session Pet.app`.
2. Copies the hook script to `~/.claude/hooks/session-pet-hook.py`.
3. Adds `Stop`, `Notification`, `PreToolUse` and `PermissionRequest` hooks to `~/.claude/settings.json`. The file is backed up first, and your existing hooks are left alone.
4. Turns on launch at login and starts the pet.

The pet appears on the right edge of your screen. Right-click it and choose **Test balonu** (test card) from the menu.

To uninstall:

```bash
./uninstall.sh
```

## How it works

```
Claude Code event (Stop / Notification / PreToolUse / PermissionRequest)
        │
        ▼
~/.claude/hooks/session-pet-hook.py
        │  finds the session name in ~/.claude/sessions/<pid>.json
        │  pulls the summary or question from the transcript, masks secrets
        ▼
~/.claude/pet/inbox.jsonl          ← one JSON line per event
        │
        ▼
Session Pet.app                    ← watches the file and shows the card
```

There is no socket or port between the hook and the app, just a file. Events that arrive while the app is closed simply stay in the file. The hook always exits with code 0, so it never slows Claude down or stops it.

## Files

```
Sources/main.swift            the app: cards, menu, event handling
Sources/Pet.swift             the pet: drawing, expressions, animations
Sources/Live.swift            what the running sessions are doing right now
Sources/Roam.swift            walking, climbing windows, falling
Sources/Grapple.swift         the grappling hook and its rope
Sources/Hero.swift            the hero suit and the landing
Sources/Minis.swift           one little pet per session
Sources/Extras.swift          outfits, talking, breaks, daily summary
Sources/SelfTest.swift        checks (`SessionPet --selftest`)
hooks/session-pet-hook.py     the Claude Code hook bridge
build.sh                      builds the .app bundle
install.sh / uninstall.sh
```

## Credits

The idea comes from [mattypark/claudeaiagentreminderguy](https://github.com/mattypark/claudeaiagentreminderguy). This version was written from scratch as a single native Mac app instead of a Hammerspoon script. The pet is inspired by Claude Code's pixel mascot and drawn in code; no image files are used.

This is not an official Anthropic project.
