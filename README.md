# Perch

Lets Claude read and use your Mac apps directly. It reads the accessibility tree instead of taking screenshots, runs several steps per call, and returns only what changed.

- **Claude Code**: register `Perch.app/Contents/MacOS/perch mcp` as an MCP server in your own `.mcp.json`. It offers four tools: `look`, `act`, `shot`, `apps`.
- **Panel**: ⌥Space opens it over any app: a small box near the right edge, or, with voice on, only the icon. It runs the official Claude Code tool (`~/.local/bin/claude`) signed in with your Claude plan, so it counts toward your plan's usage limits. It gets only Perch's four tools: no shell, no files. It starts when you open the panel and quits after 10 idle minutes, which also ends the conversation.
- **The icon**: from the moment you talk or send a request, the box is gone and a round feather icon stays at the right edge. Its ring follows your voice while it listens; dots mean it thinks, a turning ring that it works, an orange "?" that it needs you. One short line beside it shows what it hears or does. The answer comes in a bubble that goes away once there was time to read it, and stays while the pointer is on it.
  - Click the icon or the bubble for the box with the whole answer. The box never opens by itself and does not take the keyboard back.
  - To stop, point at the icon and click the red button. The conversation goes on.
  - Drag it up or down; it remembers the height. It steps aside when it would cover the control in use or a question.
- **Conversation**: say "Hey Perch", or tap ⌥Space. Then just keep talking, also while it works: a new wish changes or adds to the task. "Stop" halts the task (after 0.4 s, in case it becomes "stop listening"). "Stop listening" or "arrête de m'écouter", anywhere in a sentence, ends the conversation; what else you asked in it is still done, and "don't stop listening" does not count. "Bye", "that's all" and the like end it only on their own. So does a tap on ⌥Space or 45 quiet seconds.
- **Instant commands**: when nothing is running, a request that is exactly one of these runs at once and does not go to Claude. Spoken or typed, with or without "please".
  - scroll up / down (a bit, a lot, a page), again · descends / remonte (un peu, beaucoup, d'une page), encore. "Again" repeats the last scroll for 15 seconds.
  - zoom in / out, undo, open *app* · zoome / dézoome, annule ça, ouvre *app*. The app's name must be exact and belong to one app only.
  - in a browser: next / previous tab, new tab, go back, go forward, reload · onglet suivant / précédent, nouvel onglet, reviens en arrière, va en avant, recharge la page.
  - Anything longer or different goes to Claude. App limits, approvals and Stop apply as always. The phrases are in `Sources/Instant.swift`.
- **Showing**: during a conversation Perch notes which controls you point at (rest the pointer briefly) and click, so "make this like that" works. It does not record keystrokes, and ignores apps that are off limits.
- **The feather**: its tip marks the control Perch is using, with a few words such as "Typing in Search". It appears once there is a control to mark, shows three dots while thinking, rests on the button while a question waits, and lies down when done. It names the action and the control, never what is typed. Clicks go through it, and Perch never waits for it. With Reduce Motion on, it jumps instead of gliding. Turn it off: Perch menu > Show the feather.
- **Voice on or off**: ⌥⇧Space, from any app (⌃⌥V if macOS refuses that one), or the Perch menu, which shows the current state. Off closes the microphone at once and ends a conversation; a running task goes on. On goes back to the last language, and listens for the name if that is on. The icon shows which it is for a moment.
- **One request**: hold ⌥Space, talk, let go.
- **Listening for the name** keeps the microphone open (orange dot). Sentences that do not start with the name are dropped on this Mac: not shown, stored or sent. In a conversation, everything you say is sent to Claude as text. The microphone closes when the screen locks or the display turns off. While it is open the Mac does not go to sleep before the display does. Turn it off: Perch menu > Voice > Listen for "Perch".
- **Stop**: ⌃⌥⎋ stops everything until you choose Resume in the menu.

## Permissions
- Accessibility: required.
- Microphone: for voice only. While listening for the name, it stays open.
- Screen Recording: optional, only for `shot`.

## Limits (enforced in `Sources/Policy.swift`)
These are the defaults; `policy.json` overrides them per app. Safari web apps count as browsers and need their own entry.

| | |
|---|---|
| Browsers, System Settings | view only |
| Terminals, code editors | left click and scroll only |
| Password managers, macOS security prompts, the Claude app, Perch | off |
| Everything else | full |

- You approve each new connection, and each action whose label looks like send, delete, pay, share, install and so on (English and French). It is a word list: an action with an unusual label can get past it.
- A question appears beside its control when there is room, else at the top right. For a message it shows the recipient and first line when the window makes them clear. Only a mouse click on Allow counts, and only after one second; no answer in 60 seconds means no.
- It also asks before: signing in, subscribing, booking and quitting an app (also with ⌘Q); "OK", "Continue" and the like in a dialog that mentions money or one of those actions, or that it cannot read in full (the question quotes the dialog); Return, or text with a line break, in a web page, except in a search field. A page that draws a dialog without marking it as one is not recognised.
- Password fields are never read or filled.
- Per-app changes: Perch menu > App limits…, e.g. `{"apps": {"com.apple.Notes": "view"}}` (`off`, `view`, `click`, `full`).
- What Claude reads from a window is sent to Anthropic as part of the conversation.

## Files
- `~/Library/Application Support/Perch/config.json` (optional, for the panel; restart Perch after a change): `{"model": "claude-opus-5-6", "effort": "low", "panel": "subscription", "voice": "en-GB", "lastVoice": "en-GB", "wake": "on", "feather": "on"}`. With `"panel": "api"` it uses an API key instead, billed separately. It never switches by itself.
- `./build.sh` builds and signs. `./test.sh` runs the self-tests against Perch's own window; no permissions needed. `open -n --stdout out.txt Perch.app --args selftest web` checks dialogs, keys and scrolling on a small page of its own, shown for a few seconds. `perch selftest voice en-GB clip.aiff "expected words"` checks speech recognition on a recording. `perch selftest live` tries real Claude on the test window and uses a little of your plan's limit.
- Perch is for personal use. Anthropic does not allow giving others an app that signs in with their Claude plan; that would need API keys.
