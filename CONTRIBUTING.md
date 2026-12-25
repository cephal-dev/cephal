# Contributing to Cephal

Thank you for wanting to help. Cephal is a local-first, block-based notes app:
everything stays on the user's devices. Please read this page before opening a
pull request.

## The Contributor License Agreement

Cephal is published under the AGPL-3.0-or-later (see [LICENSE](LICENSE)).
Every contribution needs the [Contributor License Agreement](CLA.md) signed
once, by a comment on your first pull request:

> I have read the Cephal CLA (version 1.0) and I hereby sign it.

Why: the maintainer keeps the copyright of the whole project so that Cephal
can also ship where the AGPL cannot go (the Apple App Store) and so that the
maintainer can run an optional, end-to-end encrypted backup service. Your
contribution stays available to everyone under the AGPL; the CLA only lets the
maintainer distribute it under other terms as well. A pull request without a
signed CLA cannot be merged.

## Issues and pull requests

- Bugs: open an issue with the steps to reproduce, the platform and the
  version. Never paste the content of your real notes: make a small example.
- Features: features are specified in
  [FUNCTIONNAL_SPECIFICATION.md](FUNCTIONNAL_SPECIFICATION.md) (numbered
  `FR-x.y`) and tracked in [TODO.md](TODO.md). Open a discussion first for
  anything not in the specification.
- One pull request per change, small enough to review. When a feature lands,
  update its `FR` line in `TODO.md`.

## Building and checking

The app is the Flutter project in `client/` (Flutter 3.50.1, the version CI
pins).

```bash
cd client
flutter pub get
flutter analyze
dart tool/test.dart
flutter run -d linux     # or android, ios, macos, windows
```

The build needs [rustup](https://rustup.rs) on every system: the encryption is in
Rust (`client/rust/`), and the version it asks for is installed by itself.

On Linux it also needs `clang cmake ninja-build pkg-config libgtk-3-dev
libx11-dev libxi-dev libsecret-1-dev libgstreamer1.0-dev
libgstreamer-plugins-base1.0-dev`. CI runs `flutter analyze` and
`dart tool/test.dart` on every pull request: both must pass. Run `dart format` on
the files you change.

## Conventions

[CLAUDE.md](CLAUDE.md) describes the architecture and every convention; the
ones that matter most:

- Code, comments, commit messages and the specification are in **English**.
- The app is in French and English: never hard-code a user-facing string. Add
  each new string to **both** `client/lib/l10n/app_en.arb` and
  `client/lib/l10n/app_fr.arb`, and read it with `AppLocalizations.of(context)`.
- Widgets come from `package:material_ui/material_ui.dart` (and
  `cupertino_ui`), not from `package:flutter/material.dart`.
- Colors come from `Theme.of(context).colorScheme`, never hard-coded.
- Block ids are stable UUIDs: never regenerate them. Database migrations only
  add.
- A content block's `parent_id` is not necessarily its note (blocks nest): use
  the helpers listed in `CLAUDE.md`.
- New tests go in `client/test/`; a bug fix comes with a test that fails
  without it.

## Privacy

Cephal never sends notes anywhere unless the user asks for it (sync between
the user's own devices, opt-in backup). A contribution must not add
telemetry, analytics, crash reporting or any network call that the user did
not ask for. Test data must be invented: no real notes, no personal data of
anyone.

## Dependencies

A new dependency must be under a license compatible with the AGPL-3.0
(MIT, BSD, Apache-2.0, MPL-2.0, LGPL, GPL-3.0…) and open source: no
proprietary SDK. After changing `client/pubspec.lock`, regenerate the package
table of [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md):

```bash
cd client
dart run tool/third_party_notices.dart
```
