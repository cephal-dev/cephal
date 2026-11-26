# Spell check dictionaries

The Hunspell dictionaries that Cephal ships for spell check on Linux (FR-3.25). They are not kept in git.

To fetch them, run this from `client/` before building:

```bash
dart run tool/fetch_dictionaries.dart
```

The script downloads them from the LibreOffice dictionaries, at a fixed tag, and checks each file's SHA-256.

| File | Language | Source | Licence |
|---|---|---|---|
| `fr.aff`, `fr.dic` | French | Grammalecte | MPL 2.0 (`README_fr.txt`) |
| `en_US.aff`, `en_US.dic` | English (US) | SCOWL | BSD-like (`README_en_US.txt`) |

The licence files are shown in the app's licence page.

If the folder holds no dictionary, the app uses those of the system (`/usr/share/hunspell`). The `CEPHAL_DICT_DIR` environment variable points the app at another folder.

macOS, Windows, Android and iOS use the spell checker of the system, so they do not need these files.
