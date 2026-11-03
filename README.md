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
| `data/` | Sample text for experiments |

## Getting started

```bash
cd client
flutter pub get
flutter run -d linux     # or android, ios, macos, windows
flutter test
flutter analyze
```

Desktop OCR needs Tesseract: `sudo apt install tesseract-ocr tesseract-ocr-fra`. Mobile uses on-device ML Kit.
