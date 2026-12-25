# Cephal

**Your notes, on your devices, and nowhere else.**

Cephal is a note-taking app for your phone and your computer. You write notes, link them together, and find them again later. It does this without an account, without a cloud and without sending anything to a company: your notes live on your own devices, and your devices talk to each other directly.

It runs on Android, iOS, Linux, macOS and Windows, in English and in French. It is free and open source.

> **Early version.** Cephal is at version 0.8, and its author uses it every day. Some features have not yet been tried on every kind of device: keep a backup (one click in the app), and tell us what goes wrong in the [issues](https://github.com/cephal-dev/cephal/issues).

## What you can do with it

- **Write.** Each paragraph, heading, list item or image is a block you can move around, nest under another and fold away. Bold, italics, to-do lists, code, quotes: type as you would in a chat (`- ` makes a list, `# ` a heading). There is undo, find and replace, spell check, a distraction-free mode and templates.
- **Link your ideas.** Type `[[` and the name of another note to link them. Each note shows which notes point to it, and a graph draws how your notes connect. Tags (`#idea`) group notes across folders.
- **Find anything.** Search covers every word of every note, the text inside your PDFs and photos, and, if you turn it on, the meaning of what you wrote: searching "holiday" can also find the note that says "two weeks in Portugal".
- **Keep track of tasks.** Check boxes, due dates, reminders, a list of everything still open across your notes, a calendar and boards (columns you drag cards between).
- **Capture quickly.** Photos, PDFs, any file, web links, content shared from other apps, a keyboard shortcut on computers that opens a quick note from anywhere.
- **Speak instead of typing.** Record a voice note, or dictate into a note: the recording is turned into text on your device.
- **Keep your passwords.** An encrypted vault holds passwords, one-time codes and secret notes, opened with Face ID, a fingerprint or a code. It is new: keep another copy of the important ones for now.
- **Use it on all your devices.** Pair your phone and your computer once with a 6-digit code, and they keep each other up to date.

## Our choices

Cephal makes a few choices that most note apps do not. They have costs, and we would rather say so up front.

### Your notes stay on your devices

There is no Cephal account and no Cephal server. Your notes, photos, recordings and backups are stored on your devices, and the developer receives none of them, not even anonymous statistics. Read the [privacy policy](PRIVACY.md).

### Sync without a cloud

Most apps sync through a company's servers: your notes go up to them, then down to your other devices. Cephal does not. Your devices find each other **on your local network** (your home or office Wi-Fi) and exchange the changes directly, encrypted, after you have paired them with a code shown on one and typed on the other.

- **What you gain:** nobody else ever holds a copy of your notes, there is nothing to pay for and no service that can close or be breached, and it works without Internet access.
- **What it costs:** your devices sync when they are on the same network at the same time. Notes written on your phone on the train reach your computer once you are both back home. Two people cannot share a notebook.
- **When both sides changed the same note**, Cephal merges the two versions word by word, and keeps a copy of the note as it was before, in its version history.

### Artificial intelligence that runs on your device

Two features use small AI models: **search by meaning** and **turning speech into text**. Many apps send your text or your voice to an online service for that. Cephal runs the models on your own device:

| Feature | Model | Download |
|---|---|---|
| Search by meaning | granite-embedding (IBM), reduced to French and English | 73 MB |
| Speech to text (punctuation included) | TranscribePsy2 (Tether, on NVIDIA's Parakeet) | 221 MB |

- **Each model is downloaded once, only after you agree**, from Hugging Face, and checked so that it is exactly the expected file. Then it works offline.
- **They are small on purpose**, so that they run on a phone or an old laptop. They make more mistakes than the large online models: names and rare words can come out wrong in a transcript. You can always correct the text.
- **Nothing is downloaded before you ask for it**: search by meaning is off until you turn it on, and a speech model is fetched the first time you record, after you agree. The models can be deleted from the settings.

### You can always leave

Your notes are never locked in. Export a note, a folder or everything as ordinary Markdown files, which any text editor and most note apps can open. A full backup is a single zip file that also holds your notes as readable files. The formats are documented in [docs/FORMATS.md](docs/FORMATS.md).

### Hard to lose a note

Deleted notes stay 30 days in the trash. Each note keeps its earlier versions for 30 days. Cephal makes a backup of everything every day, on its own. Updates of the app keep your notes: they only ever add to the way they are stored.

## Install

Every version is on the [releases page](https://github.com/cephal-dev/cephal/releases).

| Device | How |
|---|---|
| **Windows** 10 and 11 | Download `cephal-…-windows-x64-setup.exe` and open it. No administrator rights needed. The app is not signed yet, so Windows warns you the first time: click **More info**, then **Run anyway**. |
| **Linux** (Ubuntu 24.04 and later, Debian-based) | Download `cephal_…_amd64.deb` and open it, or see [below](#linux). |
| **iPhone, iPad** | Through TestFlight, for invited testers, while the App Store version is being prepared. |
| **Android** | Coming to Google Play. Until then, build it from source. |
| **macOS** 12 and later | Download `cephal-…-macos.dmg`, open it and drag Cephal into Applications. Until the app is signed by Apple, macOS refuses it the first time: open **System Settings → Privacy & Security** and click **Open Anyway**, see [below](#macos). |

Your notes are kept when you update or uninstall the app on a computer.

## For developers

### Documentation

- [FUNCTIONNAL_SPECIFICATION.md](FUNCTIONNAL_SPECIFICATION.md): what the product does and why, requirement by requirement
- [TODO.md](TODO.md): implementation status of each requirement
- [CLAUDE.md](CLAUDE.md): code architecture and conventions
- [docs/](docs/): designs (sync, nesting), file formats, benchmarks, what was tried on real devices

### Repository layout

| Path | Content |
|---|---|
| `client/` | Flutter app (the main project) |
| `server/` | Go backend skeleton, not integrated |
| `ia/` | Python embedding prototypes, not in the app. Model training lives in [cephal-transcript-refiner](https://github.com/cephal-dev/cephal-transcript-refiner) (private for now) |
| `docs/` | Designs, file formats, benchmarks |

The speech engine for TranscribePsy2 is its own package, [parakeet_ggml](https://github.com/cephal-dev/parakeet_ggml) (MIT).

### Getting started

```bash
cd client
flutter pub get
flutter run -d linux     # or android, ios, macos, windows
dart tool/test.dart
flutter analyze
```

Building needs [rustup](https://rustup.rs) on every system: a part of the app is in Rust, and the version of Rust it asks for is installed by itself. On Linux, it also needs: `sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libx11-dev libxi-dev libsecret-1-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev`. Voice recording needs `pulseaudio-utils` (`parecord`) at run time, and spell check `libhunspell` with its dictionaries (`dart run tool/fetch_dictionaries.dart`, or the system's `hunspell-fr`).

Desktop OCR needs Tesseract: `sudo apt install tesseract-ocr tesseract-ocr-fra` (Windows: the UB Mannheim installer, found on the `PATH` or in its default folder). Android uses on-device ML Kit, iOS the system's own Vision.

### Linux

To install the latest release from a terminal:

```bash
url=$(curl -fsSL https://api.github.com/repos/cephal-dev/cephal/releases/latest | grep -o 'https://[^"]*_amd64\.deb' | head -n 1)
curl -fL -o /tmp/cephal.deb "$url" && sudo apt install /tmp/cephal.deb
```

Cephal is then in the applications menu (with a "Quick note" action) and on the command line (`cephal`, `cephal --capture`). To update, run `cephal-update`: it installs the latest release when it is newer than the one installed (it needs `curl`, no account).

The package puts the app in `/opt/cephal`; the notes, attachments, backups and models live in `~/.local/share/cephal/data` (FR-11.12), which installing, updating or removing the package never touches. A new version upgrades the database in place (migrations only add). Going back to an older version after that is not supported: keep a backup before trying one.

To build the package by hand: `flutter build linux --release`, then `client/linux/packaging/build_deb.sh <version>` (needs `dpkg-dev`, `fakeroot`).

### Windows

With the GitHub CLI (`winget install GitHub.cli`, then `gh auth login`):

```powershell
gh release download --repo cephal-dev/cephal --pattern 'cephal-*-windows-x64-setup.exe' --dir $env:TEMP\cephal
& (Get-ChildItem $env:TEMP\cephal\cephal-*-setup.exe)
```

The installer installs for the current user in `%LOCALAPPDATA%\Programs\Cephal` (its first page offers an install for all users), adds Cephal to the Start menu and to "Installed apps", from where it is uninstalled. To update, run the installer of the newer release. The portable zip is the same app: unzip it and run `Cephal\cephal.exe`.

The notes live in `%APPDATA%\Cephal\Cephal\data` (FR-11.12), which installing, updating or uninstalling never touches. Image OCR needs Tesseract (the [UB Mannheim installer](https://github.com/UB-Mannheim/tesseract/wiki), with the French data if wanted); without it images are simply not searchable by their text. To build the packages by hand: `flutter build windows --release`, then `client\windows\packaging\build_installer.ps1 <version>` (needs [Inno Setup 6](https://jrsoftware.org/isinfo.php)).

### macOS

The disk image holds `Cephal.app` for Apple silicon and Intel Macs, macOS 12 or later. Drag it into Applications; to update, drag the newer one over it. The notes live in `~/Library/Application Support/fr.cephal.cephal/data` (FR-11.12), which updating or deleting the app never touches.

Until the release is signed and notarized by Apple, macOS says it cannot check the app the first time it is opened. Click **Done**, then in **System Settings → Privacy & Security** click **Open Anyway** next to Cephal (on macOS 14 and earlier, Control-click the app and choose **Open**). This is asked once.

To build it by hand on a Mac: `flutter build macos --release`, then `client/macos/packaging/build_dmg.sh <version>`.

### iOS and Android

- **iOS**: builds go to TestFlight (`.github/workflows/ios.yml`, run by hand or on a `v*` tag), for testers invited by the developer.
- **Android**: Google Play is being set up (`.github/workflows/android.yml`, [docs/PLAY_STORE.md](docs/PLAY_STORE.md)); meanwhile build it from source (`flutter build apk --release`, or `flutter run -d <device>`).

### Releases

Pushing a tag `vX.Y.Z` builds and publishes the Linux, Windows and macOS packages (`.github/workflows/release.yml`), and sends iOS and Android builds on their way:

```bash
git tag v0.6.0 && git push origin v0.6.0
```

The releases v0.1.0 to v0.3.0 of 2025 carry no package; `cephal-update` takes the newest release that has one.

### Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Contributions need the [Contributor License Agreement](CLA.md), signed once by a comment on the first pull request.

## License

Copyright © 2025-2026 Simon Petit.

Cephal is free software: you can redistribute it and/or modify it under the terms of the GNU Affero General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](LICENSE). SPDX identifier: `AGPL-3.0-or-later`.

Cephal is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

The third-party software, models and dictionaries it uses keep their own licenses: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
