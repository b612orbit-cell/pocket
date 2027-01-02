<p align="center"><img src="docs/icon.png" width="128" alt="Pocket icon"></p>
<h1 align="center">Pocket</h1>
<p align="center">A clipboard history for the Mac that keeps your secrets to itself.</p>

<p align="center">
  <img src="docs/panel-light.png" width="380" alt="Pocket in light mode">
  <img src="docs/panel-dark.png" width="380" alt="Pocket in dark mode">
</p>

Pocket lives in the menu bar. It remembers what you copy, spots passwords in text **and in images**, and forgets everything when you lock the screen or quit.

## Download

**[Download Pocket](https://github.com/b612orbit-cell/pocket/releases/latest/download/Pocket.zip)** for Apple silicon Macs with macOS 26.

1. Unzip it, move `Pocket.app` to Applications and open it. macOS blocks it, because Pocket isn't notarized by Apple.
2. Open System Settings › Privacy & Security, scroll down and click **Open Anyway**.

The download leaves out the Keep Awake widget, which needs a signing certificate. macOS may also ask for Accessibility and Screen Recording access again after an update. [Build it yourself](#build-it) to avoid both.

## Private by design

**No logs. No account. No analytics. Offline unless you say so.**

- **Your history stays in memory.** Pocket never saves it to disk. Locking the screen or quitting erases it. Only your settings are saved.
- **Nothing leaves your Mac through Pocket.** Text reading and password detection run on your Mac, and nothing you copy is ever sent anywhere.
- **It stays offline unless you turn on new version alerts.** They are off by default. When on, Pocket asks GitHub once a day for the latest version number and nothing else. It never downloads or installs anything.
- **Passwords get extra care.** They are masked, deleted after a few minutes, and marked as hidden when you copy them again, so other clipboard apps know to skip them.
- **The widget sees none of it.** It only knows whether Keep Awake is on and which language to use.

<details>
<summary>How this was checked, and what it doesn't cover</summary>

A test copy of the app was given a made-up password, then watched while it ran. It opened no network connections, and the password didn't appear in any file it changed or in the system log. You can check the source yourself: there is no logging code, and `Updates.swift` is the only file that uses the network.

Some things are outside Pocket's control:

- With new version alerts on, GitHub sees your IP address and that the request came from Pocket, as with any website you visit.
- Other apps can read the clipboard while something is on it.
- Apple's Universal Clipboard can share ordinary copies with your own nearby devices. Passwords Pocket puts back are kept to this Mac.
- macOS may move memory to its encrypted swap file.
- Files you convert or merge on the shelf are saved, because you asked for them.

</details>

## What it does

- **Clipboard history.** Search text, links and images. Press `⌥V`, pick one, press `↩`.
- **Hides passwords.** Passwords you copy are masked and deleted after a few minutes. Images that may show one are hidden first, then Pocket asks.
- **Copy with Secrets Covered.** Makes a copy of a screenshot with its passwords painted over. The covers are solid, never blurred or pixelated, because those can sometimes be reversed.
- **Grab Text.** Press `⌥G` and select part of the screen to copy the text in it.
- **Quick answers.** Copy `20% of 45000`, a color or a US unit and the result appears next to it.
- **Copy Subject.** Cuts the main subject out of an image.
- **Shelf.** Drag files to the top of the screen to hold, convert, shrink or merge them.
- **Clean links.** Removes tracking tags such as `utm_source`.
- **Keep Awake.** Stops the Mac from sleeping for as long as you choose. There is a desktop widget for it too.
- **New version alerts.** Off by default. Turn them on to get a notification when a new version is out. Clicking it opens the download page.

<p align="center">
  <img src="docs/answers.png" width="380" alt="Quick answers">
  <img src="docs/widget-light.png" width="380" alt="The Keep Awake widget in its three states">
</p>

## Languages

The app comes in English, 简体中文, Español, Português (Brasil), 日本語, Bahasa Indonesia, Deutsch, Français, Русский, Italiano, 한국어 and 繁體中文. It follows your Mac's language, or you can pick one in Settings › General. The translations were written and checked with AI, not by native speakers, so corrections are welcome.

Password detection in images knows the word for "password" in all of them.

## Covering secrets

<p align="center"><img src="docs/covers.png" width="700" alt="Covers on different backgrounds and on tilted paper"></p>

Pocket finds passwords with Apple's text recognition and a small decision-tree model trained on generated images. After painting the covers it reads the result again, and refuses to copy it if a password is still readable.

**Check the result before you share it.** Detection isn't perfect: in the last test it found 11 of 12 images that showed a password, with no false alarms on 12 that didn't. All tests use computer-made images, so blurry photos, glare and handwriting are untested. A cover can also hint at roughly how long the hidden text was.

## Build it

You need an Apple silicon Mac with macOS 26, Xcode, and a free Apple Development certificate (Xcode › Settings › Accounts).

```bash
./build.sh
```

This creates `Pocket.app`. Move it to Applications and open it. A short guide shows you around the first time, and you can open it again from Settings › General. macOS asks for Accessibility access if you turn on Instant Paste, and for Screen Recording the first time you use Grab Text.

## How it's made

SwiftUI and AppKit, with Vision for text and subjects and WidgetKit for the widget. No third-party code.

| File | What's in it |
| --- | --- |
| `App.swift` | Menu bar item, panel, preview, shelf, shortcuts |
| `Welcome.swift` | First-run guide |
| `Settings.swift`, `Row.swift`, `Theme.swift` | Settings, list rows, colors |
| `Core.swift` | Clipboard store, password rules, file conversion |
| `ImageSecret.swift`, `SecretTrees.swift` | Password detection in images |
| `ImageTricks.swift` | Covers and subject cut-outs |
| `Quick.swift` | Quick answers |
| `Updates.swift` | Optional check for new versions |
| `Words.swift`, `languages/` | Text lookup and translations |
| `widget/` | Desktop widget |
| `training/` | Generates the images and trains the detector |
| `AppIcon.icon` | Icon, editable in Icon Composer |

## License

[MIT](LICENSE). Use it, change it and share it, as long as you keep the license text.
