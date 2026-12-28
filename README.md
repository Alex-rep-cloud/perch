# Perch

Lets Claude read and use your Mac apps directly. It reads the accessibility tree, takes a picture only for a question about how something looks, runs several steps per call, and returns only what changed.

**[Build it on your own Mac](BUILD.md)** · [Project page](https://alex-rep-cloud.github.io/perch/) · [Versions](CHANGELOG.md)

Perch is a personal project in active development. It is not made or endorsed by Apple or Anthropic.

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
- **Questions about the screen**: "What's this?", "Does this look right?", "What colour is…", "Lis ce graphique" and the like go to Claude with a picture of the window and its text, in one go. Perch decides that on this Mac, from your words (`Sources/Sight.swift`). For anything unclear Claude can still take one itself with `shot`.
  - *Which window*: the one in front, or in a conversation the one you point at while you ask (rest the pointer there briefly; while holding ⌥Space, just move it there). Only that window: nothing in front of it, no pop-ups or sheets of its own, no desktop, no Perch.
  - *When*: only for a request of yours. In a conversation every sentence counts as one, also "look at this" said to somebody else. Never while waiting for the name, in the background or from live mode's watching. "Click Save", "open…" and instant commands take none.
  - *Shown*: a camera on the icon and "Took a picture of …" for a moment.
  - *Never*: apps that are off, password managers, system prompts, the Claude app. Password fields are painted over, also when their text was made visible, if they are labelled as one. If Perch cannot be sure where they are (a window that keeps moving or is too large to check, a password being typed out of its sight), there is no picture and it says why. A password shown as ordinary text is not recognised.
  - The picture is a JPEG with one pixel per point (at most 1920 wide or high), kept in memory and never written to disk. It goes to Anthropic as part of the conversation, and is forgotten with it.
- **Dragging**: "Move this file to the folder on the right", "Select the first line", "Put this card in Done". Perch drags with your real mouse, because no app offers another way. It uses the real mouse for nothing else than dragging and the few clicks an app does not take otherwise.
  - *Taking over*: move the mouse, click, or press any key, and the drag is cancelled at once: Escape first, then the button, back where it began, so that nothing is dropped. Perch then waits for you. ⌃⌥⎋ and the red button do the same. A nudge of a point or two does not count.
  - It begins only once your hand has been off the mouse and keys for a quarter of a second, and never holds the button longer than 4 seconds. Afterwards the pointer is back where you left it. If Perch crashes in the middle of a drag, the button stays down until you click, or until Perch is opened again. Meanwhile a hand shows on the icon.
  - *Asks first*, naming what goes where, only when the end is the Trash, an upload area, something shared, a message, another app’s web page or the Applications folder, when the thing dragged has guests, or on a page for paying or signing in. Drawing, moving, reordering and resizing just happen. After your answer it looks at both ends again.
  - *Where*: both ends, and whatever lies on top there, must be apps with full access. Never on claude.ai or in a password field.
- **Picture of a part**: "Save a picture of the vest on this page", "Take a screenshot of this chart", "Fais une capture du tableau". Perch saves just that part of the window as a PNG on your Desktop, at the full sharpness of the display, and says where, with a button to show it in Finder (`Sources/Keep.swift`).
  - It uses the picture Perch can already take of that window: the mouse stays yours, nothing lying over the window gets in, and password fields are painted over. Never of apps that are off, password managers, system prompts or the Claude app.
  - Only when you ask for one to keep, and one file for each time you ask, unless you ask for more. The name is the date and time, and no file is ever replaced. "What's this?" still saves nothing.
  - If the window moved, changed size or shows something else since Claude looked, nothing is saved and Claude has to look again. macOS may ask once whether Perch may save to the Desktop; the answer is yours.
- **The macOS screenshot tool**: only when you ask for it. Perch presses your shortcut for the selected area (⌘⇧4 unless you changed it) and drags over the part: "Press command shift 4 and select the picture", "Fais commande maj 4 sur la photo". If your Mac sends screenshots to the clipboard, the picture is there after about 2 seconds, ready to paste, and Perch says so only once a new picture has really arrived. As a file it takes some 6 seconds, because macOS first shows its small preview; so does a second picture right after the first. If nothing was taken, Perch says that and closes the tool.
  - macOS takes this picture, so Perch cannot paint anything over. It refuses when an app that is off, a password manager, the Claude app, a system prompt, a password field or a window it cannot check, such as a pop-up, shows in that part.
  - It changes none of your screenshot settings. If they send screenshots to another app, it says so and takes none. It never reads what else is on your clipboard. macOS may ask once whether Perch may look into that folder.
- **The feather**: its tip marks the control Perch is using, with a few words such as "Typing in Search". It appears once there is a control to mark, shows three dots while thinking, rests on the button while a question waits, and lies down when done. It names the action and the control, never what is typed. Clicks go through it, and Perch never waits for it. With Reduce Motion on, it jumps instead of gliding. Turn it off: Perch menu > Show the feather.
- **Voice on or off**: ⌥⇧Space, from any app (⌃⌥V if macOS refuses that one), or the Perch menu, which shows the current state. Off closes the microphone at once and ends a conversation; a running task goes on. On goes back to the last language, and listens for the name if that is on. The icon shows which it is for a moment.
- **One request**: hold ⌥Space, talk, let go.
- **Listening for the name** keeps the microphone open (orange dot). Sentences that do not start with the name are dropped on this Mac: not shown, stored or sent. In a conversation, everything you say is sent to Claude as text. The microphone closes when the screen locks or the display turns off. While it is open the Mac does not go to sleep before the display does. Turn it off: Perch menu > Voice > Listen for "Perch".
- **One Perch at a time**: a second copy says that Perch is already running, and closes before it takes any shortcut or connection. Copies built before 27 December 2026, 21:50 do not check this.
- **Stop**: ⌃⌥⎋ stops everything until you choose Resume in the menu.
- **Live mode (prototype)**: Perch menu > Live mode (prototype). Off unless you turn it on. Switching it restarts Claude Code once nothing is running, which begins a new conversation.
  - *Acts while Claude is still writing*: each step runs as soon as Claude has written it. Limits, approvals and Stop apply to every step as always. If Claude's answer is cut off, nothing further runs, and Claude is told what already ran.
  - *Watches while in use*: during a conversation or a task, Perch keeps up with the front window and sends Claude only what changed, with your next message or the next result of a step, never by itself. That includes a window you switch to, unless its app is off. It ends with the conversation and the task, and nothing is kept.
  - *Finishes without a last word from Claude*: when Claude said beforehand that these are the last steps, and they visibly worked, Perch shows what was done at once. Claude still takes its turn after a question, also one that came with a picture, a failed step, an approval, a new dialog, an error text, a screen that did not change or could not be read well, anything you said meanwhile, and always in the Claude app and on claude.ai. “Done” means that the steps ran and something changed, not that somebody checked the outcome.
  - Perch menu > Live mode: last times shows how long the latest requests took. It is kept in memory only.
- **Act while I speak (prototype)**: Perch menu > Act while I speak (prototype). Off unless you turn it on. It works with and without live mode, and changing it does not end the conversation.
  - *Cuts what you say into phrases* at "and", "then" or a comma, on this Mac. The speech model hands out words about once a second, so an action comes roughly half a second to one and a half seconds after you have said it. In "Open Safari, go to the next tab and find a jazz playlist", the first two are done while you are still talking.
  - *Early, only what loses nothing*: opening an app, scrolling, and in a browser next tab, previous tab and new tab. In the order you say them: a phrase that is not one of these holds up all that follow. Going back, reloading, undo and everything else waits until the sentence is over, and nothing that needs your approval is done or asked before that.
  - *The rest goes to Claude* with your whole sentence and a note of what is done already. If the whole sentence is made of instant commands, Claude is not asked at all.
  - *If you change your mind*: "Open Safari… no, Brave" opens Brave. Safari may have come up by then; Perch does not close it again. "Open Safari, but only if…" waits for Claude. Stop drops what is left of the sentence.
  - While Claude is working on something, all you say belongs to that task, as before.
  - Perch menu > Act while I speak: last times shows how long before the end of the sentence the first action was done. It is kept in memory only.
- **Point and ask (prototype)**: Perch menu > Point and ask (prototype). Off unless you turn it on. Point at something, ask "What's this?", and a short answer is said aloud while the full one is still being written (`Sources/PointAndAsk.swift`).
  - *Two Claudes*: a small, quick one (Haiku) speaks one or two sentences; the usual one writes the full answer in the bubble. Both use your Claude plan, so a question counts twice, the quick one for little. If the two differ, trust the written one.
  - *What the quick one gets*: a sharp cut-out of 360 by 260 points around the pointer, the whole window tiny, and up to 6,000 characters of its text. No tools: it cannot click or read anything else.
  - *Pointing*: wherever the mouse is when the question is complete, also for a single ⌥Space question or a typed one, and it says which window is meant. A pink circle marks the place in the pictures, not on your screen. On nothing, or on Perch's own box, the front window goes whole.
  - *Hidden stays hidden*: all pictures are made from one in which the password fields are painted over already. Apps that are off, password managers and the Claude app get none, and no quick answer.
  - *The voice* is the Mac's, English or French by the answer, also when Perch's microphone is off. While it speaks, Perch does not listen, so "stop" is not heard: click the red button, press ⌥Space or ⌃⌥⎋, or type the next request.
  - Only questions about the screen get a quick answer, not actions or other questions. Perch menu > Point and ask: last times shows how long the latest took. It is kept in memory only.

## Permissions
- Accessibility: required.
- Microphone: for voice only. While listening for the name, it stays open.
- Screen Recording: for pictures. Without it Perch answers from the text and shows a button to the right page: System Settings > Privacy & Security > Screen & System Audio Recording. Reopen Perch after turning it on. macOS may warn now and then that Perch can record the screen; that is its own reminder.

## Limits (enforced in `Sources/Policy.swift`)
These are the defaults; `policy.json` overrides them per app. Safari web apps count as browsers and need their own entry.

| | |
|---|---|
| Browsers, System Settings | view only |
| Terminals, code editors | left click and scroll only |
| The Claude app | prompt only, see below |
| Password managers, macOS security prompts, Perch | off |
| Everything else | full |

- Dragging, saved pictures and area screenshots are for Perch's own panel only, and only while something you asked for is under way. Other Claudes are neither told of them nor allowed to use them. In live mode they wait until Claude's call is complete.
- You approve each new connection. For something you asked for in Perch's own panel, it asks before (`Sources/Kept.swift`):
  - *paying*: buying, ordering, subscribing, booking, transferring money;
  - *passwords, signing in or out, connecting or allowing* accounts, devices and permissions;
  - *publishing*: sending, posting, sharing, uploading, submitting, inviting, calling, joining a call or meeting;
  - *downloading and installing*;
  - *deleting*: also emptying, discarding, replacing, clearing, resetting, the Delete key with something selected, and dragging to the Trash.
- Everything else just happens: drawing, moving, resizing, saving, quitting, ordinary buttons, and spots without a label.
- A message box without a name, and a button that shows none beside it, are judged by what is around them (`Sources/Composer.swift`): something that sends beside the box, a list of messages over it, a page or app for messages, or what the page calls the button inside. Then Return and the button ask, once something is written. Search fields, address bars, table cells, documents and boxes with another name do not.
- It goes by words and places, in English and French. A button with an unusual name, only a picture, or another language can get past it, and so can an unnamed box with nothing around it that speaks of messages; a harmless one that is called "Clear" or "Share view" still asks. "Like" and "Follow" do not ask.
- Other Claudes that you connected are asked about more: also quitting, "confirm", unlabelled spots and Return in any web page.
- A question appears beside its control when there is room, else at the top right. For a message it shows the recipient and first line when the window makes them clear. Only a mouse click on Allow counts, and only after one second; no answer in 60 seconds means no.
- "OK", "Continue", "Save", "Quit" and the like are judged by the dialog or form around them: it asks when that mentions one of those kinds, unsaved work or guests, or cannot be read in full, and quotes it. Return, or text with a line break, in a web page asks when the field is for a message, or its form sends, pays or signs in. A page that draws a dialog without marking it as one is not recognised.
- Password fields are never read or filled.
- Per-app changes: Perch menu > App limits…, e.g. `{"apps": {"com.apple.Notes": "view"}}` (`off`, `view`, `click`, `full`). The Claude app takes only `off`, `view` or `prompt`; anything else counts as `prompt`.
- What Claude reads from a window is sent to Anthropic as part of the conversation.

## In the Claude app
Perch can read and scroll there, open chats, projects and threads from the sidebar and the overview, start a new one, go back, and write in the message box. For example: "In my garden project in Claude, ask which roses need water."

- **Sending always asks**: the question shows where the message goes and all of its text. If the text or the chat changes while you read, it asks again. When Perch cannot tell where it goes, the question says so.
- **It leaves everything else to you**: Allow, Deny and every other answer to a permission request or question, dialogs, menus, settings, model and permission choices, attachments, share, archive, delete, stop, and links inside messages.
- While a permission request, dialog or menu is open there, Perch does nothing but read and scroll. It never sends that app a key press or a mouse click.
- The send button counts only by its place, in the row of the message box Perch writes in, whether it is called "Send message" or "Send". Any other "Send", as on an email draft or a question card, is left to you, and with two that could be meant it sends nothing.
- It asks before replacing a draft you wrote. A message with an attachment is yours to send.
- Only Perch's own panel may do this. Other Claudes that use Perch, such as Claude Code sessions, still cannot reach the Claude app.
- It goes by an element's place in the window, not its name, and refuses what it does not recognise (`Sources/ClaudeWindow.swift`). An update of the Claude app, or another display language, can therefore stop it from working there until Perch is adapted.

### claude.ai in a browser
In a browser with full access, Perch reads, scrolls, follows links, uses the navigation and writes in the message box on claude.ai. The same rules hold as in the app:

- Sending asks, with the full text. Permission requests, question cards, dialogs and every button Perch does not recognise are left to you, also in pages shown inside claude.ai.
- It presses no keys on the page. The browser's own shortcuts (tabs, address, back, forward, reload, zoom) and its File, View, History, Tab and Window menus work as before; the Edit menu and "undo" do not.
- It goes by the page's own address, so claude.ai.example.com is an ordinary site. Without a readable address, a page built like Claude is treated as claude.ai.
- Other websites are as before.

## Files
- `~/Library/Application Support/Perch/config.json` (optional, for the panel; restart Perch after a change): `{"model": "claude-opus-5-6", "effort": "low", "panel": "subscription", "voice": "en-GB", "lastVoice": "en-GB", "wake": "on", "feather": "on", "live": "off", "speaking": "off", "pointAndAsk": "off"}`. With `"panel": "api"` it uses an API key instead, billed separately. It never switches by itself.
- `./build.sh` builds and signs. `./test.sh` runs the self-tests against Perch's own window; no permissions needed. `open -n --stdout out.txt Perch.app --args selftest web` (or `site`, for the claude.ai rules) checks dialogs, keys and scrolling on a small page of its own, shown for a few seconds. `perch selftest voice en-GB clip.aiff "expected words"` checks speech recognition on a recording. `perch selftest phrases` checks how speech is cut and what may run early, and `selftest saying en-GB clip.aiff` shows it for a recording, without doing anything; `perch selftest early` and `finish` check live mode without a window, `selftest follow` and `ending` with one; `selftest trying` asks real Claude six things that should or should not end early; `selftest finishcode` checks the installed Claude Code against a stand-in on this Mac, without using your plan, which is worth repeating after it updates; a part with `+`, such as `selftest claude+`, runs the usual checks through live mode, and `selftest timing off` or `on` measures six requests to real Claude. `selftest pointask` checks the quick answers with stand-ins and no sound, `selftest quick folder` asks the real quick one about pictures in a folder, `selftest pointing` (started with `open`) about a small page of its own, with `aloud` to hear it. `selftest keep` checks saving part of a window, into a temporary folder; `selftest drag` checks dragging with a stand-in for the mouse; `selftest dragging` with `aim`, `hand`, `page`, `alone`, `crash` or `shot` takes the real mouse for half a minute on a window of its own (`shot` saves one real screenshot and puts it in the Trash). `selftest quietly parts.txt results.txt`, started with `open` like `web`, runs the parts listed in a file while nobody is at the Mac, and stops at the first touch. `selftest sight` checks questions about the screen; started with `open` like `web`, `selftest picture` takes real pictures of a small page of its own, and `selftest seeing off` or `on` asks real Claude about that page, six requests. `perch selftest live` tries real Claude on the test window and uses a little of your plan's limit.
- Everyone uses their own access to Claude: an API key, or Claude Code with their own sign-in. See [BUILD.md](BUILD.md#4-connect-claude).

## License
[MIT](LICENSE)
