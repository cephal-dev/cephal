# Cephal

A local-first, block-based personal knowledge management app. Everything is a block (notes, folders, headings, paragraphs, images, PDFs, bookmarks), linked together with `[[wiki links]]`, searchable offline, and stored in SQLite on your own devices.

Targets: Android, iOS, Linux, macOS, Windows.

## Status

Working today: block editor with Markdown shortcuts, `[[note]]` links, folders with drag-and-drop, breadcrumbs, full-text search, images, PDFs and web bookmarks.

Not yet done: backlinks, tags, block references, export, sync, semantic search. See [TODO.md](TODO.md).

## Documentation

- [FUNCTIONNAL_SPECIFICATION.md](FUNCTIONNAL_SPECIFICATION.md) — what the product does and why
- [TODO.md](TODO.md) — implementation status per requirement
- [CLAUDE.md](CLAUDE.md) — code architecture and conventions

## Repository layout

| Path | Content |
|---|---|
| `client/` | Flutter app (the main project) |
| `server/` | Go backend skeleton, not integrated |
| `ia/` | Python prototypes for local embeddings (ONNX) |

## Installing on Linux

Each release `vX.Y.Z` carries `cephal_X.Y.Z_amd64.deb`, built by `.github/workflows/release.yml` on Ubuntu 24.04 (it installs on 24.04 and later). The repository is private, so the GitHub CLI downloads it:

```bash
sudo apt install gh && gh auth login        # once
gh release download --repo cephal-dev/cephal --pattern 'cephal_*_amd64.deb' --dir /tmp/cephal
sudo apt install /tmp/cephal/cephal_*_amd64.deb
```

Cephal is then in the applications menu (with a "Quick note" action) and on the command line (`cephal`, `cephal --capture`). To update, run `cephal-update`: it installs the latest release when it is newer than the one installed.

**Your notes are kept across updates.** The package puts the app in `/opt/cephal`; the notes, attachments, backups and models live in `~/.local/share/io.tilmant.cephal/data` (FR-11.12), which installing, updating or removing the package never touches. A new version upgrades the database in place (migrations only add). Going back to an older version after that is not supported: keep a backup (home menu) before trying one.

To publish a release: `git tag v0.4.0 && git push origin v0.4.0` (the releases v0.1.0 to v0.3.0 of 2025 carry no package; `cephal-update` takes the newest release that has one). To build the package by hand: `flutter build linux --release`, then `client/linux/packaging/build_deb.sh <version>` (needs `dpkg-dev`, `fakeroot`).

## Installing on Windows

Each release also carries `cephal-X.Y.Z-windows-x64-setup.exe` (installer) and `cephal-X.Y.Z-windows-x64-portable.zip`, built by the same workflow on a Windows runner (Windows 10 and 11, x64). With the GitHub CLI (`winget install GitHub.cli`, then `gh auth login`):

```powershell
gh release download --repo cephal-dev/cephal --pattern 'cephal-*-windows-x64-setup.exe' --dir $env:TEMP\cephal
& (Get-ChildItem $env:TEMP\cephal\cephal-*-setup.exe)
```

The installer needs no administrator rights: it installs for the current user in `%LOCALAPPDATA%\Programs\Cephal` (its first page offers an install for all users), adds Cephal to the Start menu and to "Installed apps", from where it is uninstalled. To update, run the installer of the newer release. The portable zip is the same app: unzip it and run `Cephal\cephal.exe`. The builds are not signed yet, so SmartScreen warns on the first launch ("More info" → "Run anyway").

**Your notes are kept across updates.** They live in `%APPDATA%\Cephal\Cephal\data` (FR-11.12), which installing, updating or uninstalling never touches. Image OCR needs Tesseract (the [UB Mannheim installer](https://github.com/UB-Mannheim/tesseract/wiki), with the French data if wanted); without it images are simply not searchable by their text. To build the packages by hand: `flutter build windows --release`, then `client\windows\packaging\build_installer.ps1 <version>` (needs [Inno Setup 6](https://jrsoftware.org/isinfo.php)).

## Getting started

```bash
cd client
flutter pub get
flutter run -d linux     # or android, ios, macos, windows
flutter test
flutter analyze
```

Desktop OCR needs Tesseract: `sudo apt install tesseract-ocr tesseract-ocr-fra` (Windows: the UB Mannheim installer, found on the `PATH` or in its default folder). Mobile uses on-device ML Kit.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Contributions need the [Contributor License Agreement](CLA.md), signed once by a comment on the first pull request.

## License

Copyright © 2025-2026 Simon Petit.

Cephal is free software: you can redistribute it and/or modify it under the terms of the GNU Affero General Public License as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. See [LICENSE](LICENSE). SPDX identifier: `AGPL-3.0-or-later`.

Cephal is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

The third-party software, models and dictionaries it uses keep their own licenses: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
