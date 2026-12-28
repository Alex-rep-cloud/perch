# Versions

Each version has its own link to the code, and a list of exactly what changed.

## 0.8.0 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/8471cef160f70eb5783512b164c571508a44d3bc) · [Changes since 0.7.1](https://github.com/Alex-rep-cloud/perch/compare/bccbcd39be587bfc45332deb5c8ef7c913a76244...8471cef160f70eb5783512b164c571508a44d3bc)

- Fewer questions: for what you ask in its own panel, Perch now asks only before paying, passwords and sign-ins, connecting, sending or publishing, calling or joining a meeting, downloading or installing, and deleting. Everything else just happens, including most dragging, saving and quitting.
- It also asks before it sends from a message box or a button without a label. It goes by words and places, so an unusual one can still get past it. See [the limits](README.md#limits-enforced-in-sourcespolicyswift).
- Takes area screenshots with the macOS shortcut (⌘⇧4) when you ask for that, also when they go to the clipboard.

## 0.7.1 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/bccbcd39be587bfc45332deb5c8ef7c913a76244) · [Changes since 0.7.0](https://github.com/Alex-rep-cloud/perch/compare/62348444f4f8e06aa11a622c757f0c354ddfd4e6...bccbcd39be587bfc45332deb5c8ef7c913a76244)

- "Point and ask" now has this name everywhere: in the menu, the code and the guide. Nothing else changed.

## 0.7.0 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/62348444f4f8e06aa11a622c757f0c354ddfd4e6) · [Changes since 0.6.0](https://github.com/Alex-rep-cloud/perch/compare/1573605049400ca9534dae8f51815fefd4755ec9...62348444f4f8e06aa11a622c757f0c354ddfd4e6)

- New switch "Point and ask (prototype)", off by default. Rest the mouse on something and ask "What's this?": a small Claude model says a short answer aloud, while the main one writes the full answer. Each question then counts twice toward your Claude plan's limits.
- The small model gets a sharp picture of the part around the pointer, a tiny one of the whole window, and some of its text. Password fields that Perch recognises are painted over, and apps that are off are never pictured.
- So far this is checked by Perch's own tests only, not yet in real apps or by ear.

## 0.6.0 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/1573605049400ca9534dae8f51815fefd4755ec9) · [Changes since 0.5.0](https://github.com/Alex-rep-cloud/perch/compare/cb2bdd2e7e8bd0fc3e6833eec00e290d56eacb8b...1573605049400ca9534dae8f51815fefd4755ec9)

- New switch "Act while I speak (prototype)", off by default. Perch cuts what you say into phrases and runs harmless ones, such as opening an app, scrolling or switching browser tabs, before the sentence is over. Everything else waits for the full sentence and the usual approval.
- So far this is checked by Perch's own tests only, not yet with a real voice, real apps or real Claude.

## 0.5.0 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/cb2bdd2e7e8bd0fc3e6833eec00e290d56eacb8b) · [Changes since 0.4.0](https://github.com/Alex-rep-cloud/perch/compare/cc25539e911b2dbdca57784d883b3e54b980128a...cb2bdd2e7e8bd0fc3e6833eec00e290d56eacb8b)

- Drags with the real mouse, and asks first when that may move or change something. Take the mouse back and it stops without dropping anything.
- Saves part of a window as a PNG on the Desktop when you ask for it.
- Recognises the "Send" button in Claude project chats, and still asks before every message.

## 0.4.0 (28 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/cc25539e911b2dbdca57784d883b3e54b980128a) · [Changes since 0.3.0](https://github.com/Alex-rep-cloud/perch/compare/735d95ef23a47deed680c835f4dda61548bc8c19...cc25539e911b2dbdca57784d883b3e54b980128a)

- Live mode: a task now ends as soon as its last steps have visibly worked, without waiting for Claude's closing message. Live mode is still a prototype and off by default.
- New feather icon for the app and the menu bar.

## 0.3.0 (27 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/735d95ef23a47deed680c835f4dda61548bc8c19) · [Changes since 0.2.0](https://github.com/Alex-rep-cloud/perch/compare/f0624d240616b67ce383bc05b950bba011528ea5...735d95ef23a47deed680c835f4dda61548bc8c19)

- Answers questions about how something looks: Perch sends Claude a picture of that one window, with its text. Password fields that Perch recognises are painted over, and apps that are off are never pictured.
- Shows a camera on the icon when it takes a picture.

## 0.2.0 (27 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/f0624d240616b67ce383bc05b950bba011528ea5) · [Changes since 0.1.0](https://github.com/Alex-rep-cloud/perch/compare/39e28a8cd296e11f27f1a5fd25b67f124e7bbc1e...f0624d240616b67ce383bc05b950bba011528ea5)

- Writes messages in the Claude app and on claude.ai, and shows the full text before sending. Permission requests there stay yours to answer.
- Live mode, a prototype that is off by default: starts acting while Claude is still writing.
- Only one copy of Perch can run at a time.

## 0.1.0 (27 December 2026)

[Code](https://github.com/Alex-rep-cloud/perch/tree/39e28a8cd296e11f27f1a5fd25b67f124e7bbc1e)

- Reads and acts in Mac apps, by voice or text.
- Instant commands, the feather, approvals, app limits, and a shortcut that turns voice on and off.
