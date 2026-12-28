# Build Perch on your own Mac

There is no download. You build Perch from the code in this repository, which takes a few commands in Terminal.

## What you need

- A Mac with Apple silicon and macOS 26 or later.
- Apple's command line tools with the macOS 26 SDK. Install them with `xcode-select --install`, or install Xcode 26.
- A way to use Claude: an API key, or Claude Code with your own account. See step 4.

## 1. Get the code and build it

```sh
git clone https://github.com/Alex-rep-cloud/perch.git
cd perch
./build.sh
```

This makes `Perch.app` in the same folder. It can take a few minutes. The compiler prints some warnings on the way; the build worked if the last line starts with `built Perch.app`.

## 2. Signing

`build.sh` signs the app with the first code signing identity it finds on your Mac. If there is none, it signs the app without one ("ad hoc"). Both run on your own Mac.

The difference shows when you build again. With an identity, macOS keeps the permissions you gave Perch. Without one, it treats each new build as a new app: remove the old Perch from the Accessibility list and add it again.

To get an identity, sign in with your Apple Account in Xcode > Settings > Accounts, choose Manage Certificates, and add an Apple Development certificate. A free account is enough.

Your certificate holds your name and your account's email address, and so does every app signed with it. Keep that in mind before you give a built copy to anyone.

## 3. Open it and give it permission

```sh
open Perch.app
```

A feather appears in the menu bar. Perch has no Dock icon.

| Permission | Needed for | When |
|---|---|---|
| Accessibility | Reading and using your apps | Always. macOS asks at the first start; turn on Perch in System Settings > Privacy & Security > Accessibility. |
| Microphone | Voice | macOS asks the first time Perch listens. To type only, choose Perch menu > Voice > Off. |
| Screen Recording | Questions about how something looks | Optional. Turn it on from the Perch menu, then reopen Perch. Without it, Perch answers from the text and cannot save pictures. |
| Desktop folder | Saving a picture of part of a window | macOS may ask the first time Perch saves one. |

Accessibility lets Perch act in your apps, so read [the limits](README.md#limits-enforced-in-sourcespolicyswift) first.

## 4. Connect Claude

Each person uses their own access to Claude. Perch comes with none.

### With an API key

1. Create a key in the [Claude Console](https://platform.claude.com/). Use is billed to you by Anthropic.
2. Quit Perch, then create `~/Library/Application Support/Perch/config.json` with this content. If the file exists, add the `panel` entry to it.

   ```json
   {"panel": "api"}
   ```
3. Open Perch and choose Perch menu > Set Claude API key…. The key is kept in your Keychain.

### With Claude Code and your own account

This is the default setting. Perch starts Anthropic's own, unmodified Claude Code tool in the background. [Install Claude Code](https://code.claude.com/docs/en/setup), run `claude` once in Terminal and sign in there. This needs a paid Claude plan or a Console account. Perch never sees your sign-in. What you ask counts toward your plan's limits.

Anthropic asks developers to use API keys in products they build, and does not allow other apps to offer a Claude sign-in. It also says that this does not stop a person from signing in to the unmodified Claude Code with their own subscription. Read [the current rules](https://code.claude.com/docs/en/legal-and-compliance) and decide for yourself. If you are not sure, use an API key.

## 5. Try it

Open TextEdit with an empty document, press ⌥Space and ask for "a short shopping list".

- **⌃⌥⎋** stops everything.
- Browsers start as view only. Change that per app in Perch menu > App limits….
- `./test.sh` runs Perch's own tests. Keep the Mac unlocked while they run. Small test windows appear for a moment.

## If something goes wrong

- **`unable to load standard library for target 'arm64-apple-macos26.0'`, or a missing SDK**: your command line tools are too old. Update them in System Settings > General > Software Update.
- **"Panel: Claude Code is not installed" in the menu**: Perch looks for `claude` in `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.
- **Perch cannot see or use any app after a new build**: see step 2.
- **"Perch is already running"**: only one copy can run at a time. Quit the other one from its menu.
