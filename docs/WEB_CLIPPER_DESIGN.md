# Web clipper design (the browser extension)

Status: **proposed** on 2026-12-26, nothing built. Requirements: FR-9.14 to FR-9.16. It replaces a draft of 2026-12-25 that was never committed, written without the web page capture (FR-9.8) and the vault's extension (FR-11.18) in view; §9 says what changed.

## 1. What is missing today

Web page capture exists (FR-9.8, `lib/web/`): the app fetches a link and keeps its readable text under it. It has three limits, all from the same cause: **the app fetches the page itself, without the user's session**.

- A page behind a login or a paywall gives its public part only.
- A page drawn by JavaScript gives its description only.
- On a computer, the link has to be copied and pasted: there is no share sheet.

A browser extension removes the three: it reads the page as the user sees it, where they read it. On phones nothing changes: the share sheet (FR-9.2) already does this job.

Not goals: reading or searching the notes from the browser, a server or an account, Safari, extensions of mobile browsers.

## 2. The four decisions

1. **One extension for the clipper and the vault.** The vault design already plans one (`VAULT_DESIGN.md` §8.3). Two extensions would mean two installs, two reviews in each store and two ways to reach the app.
2. **The way the vault chose: native messaging.** The browser starts a small helper program, which reaches the app. No port is opened and no token is kept (§4).
3. **The app reads the page, not the extension.** The extension sends the HTML of the page as displayed; `ReadablePage.parse` turns it into Markdown, as for a shared link. One extractor to maintain, and a page gives the same note by either way.
4. **A clip is the note that FR-9.8 makes.** Same shape, same `source` property: nothing new for search, sync, export or the user.

## 3. What the user sees

### 3.1 In the browser

The toolbar button, a shortcut, or "Clip to Cephal" in the right-click menu of a page, a selection or a link opens a small popup:

- **What to keep:** the **article** (the default), the **selection** (chosen by itself when something is selected), the **link** alone, or a **screenshot** of the visible part.
- **The title,** which can be changed.
- **The folder** (the Inbox by default, the last ones used, a search) and **tags**, completed from the app's.
- **A comment.**
- **Save.** With the defaults, a clip is one click and Enter.

After saving, the popup says what was kept: "Saved with its text", or "Saved as a link: no article was found in this page". A page already kept is announced before saving ("Kept on 3 December"); saving again makes another note and never overwrites one.

The shortcut proposed is Alt+Shift+C, to check in each browser. Ctrl+Shift+S, in the first draft, is the screenshot shortcut of Firefox and Edge.

A link clipped from the right-click menu is not displayed anywhere: the app fetches it, as FR-9.8 does.

### 3.2 In the app

Settings › Capture gets a **Browser extension** entry on computers, off by default: on or off, the browsers found with the link to install the extension, and when the last clip arrived.

A clip arrives quietly: the home list refreshes and a message says "Clipped: *title*", with "Open". The user is never taken away from the note they are in.

### 3.3 The note

| Kept | Blocks, after the title |
|---|---|
| Article | the comment as paragraphs, the link, the page's text **nested under the link, folded** (`DERIVED_TEXT_DESIGN.md`) |
| Selection | the same, with the selected text, **shown**: the user picked it |
| Link | the comment, the link |
| Screenshot | the comment, the link, the image nested under it, whose text is read (FR-9.3) |

- The note has the `source` property, as today, holding the link as it was. No other property: the site, the author and the date are in the line above the text (`PageText.markdownOf`).
- Tags go on the title, as `#tags`.
- A title in use gets a number (FR-2.6).
- **Already kept** compares addresses without what does not name the page: `www.`, the fragment, a final slash, tracking parameters (`utm_*`, `fbclid`, `gclid`). They are cleaned to compare only, so pages kept before the extension existed are recognised too.

## 4. From the browser to the app

```
 page ──► extension ──► helper ──► clips/ folder ──► app ──► note
          (browser)     (started by   (on disk)
                         the browser)
```

1. The extension sends one message to the helper, through the browser's native messaging.
2. The helper writes the clip in the `clips/` folder of the app's data folder, under a temporary name, then renames it. **From there the clip cannot be lost**, and the popup can say so.
3. It tells the running app, over the local socket the vault needs too. The app makes the note, deletes the file, and answers with what it kept.
4. **App closed:** the popup says "Saved: it will be in Cephal when you open it". The app takes in the folder at its start.

A clip carries an identifier. The app keeps the last ones it took in, so that a clip sent twice makes one note.

The helper holds no logic: it never opens the database and knows nothing of blocks.

### 4.1 Why not a local HTTP server

The first draft had the app listen on `127.0.0.1`, as Joplin does. Compared with the helper:

| | Native messaging | Local HTTP |
|---|---|---|
| Who can call | our extension only: the browser checks the identifier listed in the manifest | any program and any web page can try: a token, and checks of `Host` and `Origin`, are ours to get right |
| Setting it up | turning on one setting | the setting, then a pairing code in each browser |
| App closed | the helper still keeps the clip | nothing answers: the extension needs a queue of its own |
| For the vault | what it plans already | a second way in, for passwords |
| Browsers in a snap or a Flatpak | goes through a portal, fragile (§4.3) | works |

The last line is the only reason to come back to HTTP, and only for the browsers concerned.

### 4.2 Limits and setup

- **Size.** Chrome takes messages of [64 MiB to the helper and 1 MB back](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging); Firefox [4 GB and 1 MB](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging). A page is cut off at 5 MB of HTML, the limit of FR-9.8, and becomes a link beyond it.
- **Manifests.** Each browser finds the helper through a small file in the user's own folders, or a registry key of the user on Windows ([Firefox](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_manifests)). The app writes them when the setting is turned on and removes them when it is turned off: no installer, no administrator rights, and the portable zip works too. It writes them again at start when its own place has changed. Edge's places are still to be checked.
- **The helper** ships beside the app on Linux, macOS and Windows. Rust is the candidate: the app is already built with it (`client/rust/`).

### 4.3 Firefox on Ubuntu

Ubuntu's Firefox is a snap: native messaging goes through a portal there, which [looks for manifests in `~/.mozilla/native-messaging-hosts/`](https://discourse.ubuntu.com/t/call-for-testing-native-messaging-support-in-the-firefox-snap/29759?page=5). KeePassXC works this way, with [breakages reported on 24.04](https://bugzilla.mozilla.org/show_bug.cgi?id=1930119). **To try first, before anything else is written** (§7, step 0). Flatpak browsers were not looked into.

## 5. Reading the page

### 5.1 In the extension

On the user's gesture, a script runs in that tab only (`activeTab`). It works on a copy of the page and never changes the one displayed:

- **what is not displayed** is marked `hidden`, which the extractor already leaves out. The app cannot know it from the HTML alone;
- scripts, styles and forms are removed, so that nothing typed in the page leaves it;
- the HTML goes out with the page's address and title. For a selection, only the HTML of what is selected.

Out of reach: frames of another site, parts of a page closed to scripts (closed shadow roots), and the browser's own PDF viewer. For a PDF the popup offers the link only.

### 5.2 In the app

- **Article:** `ReadablePage.parse(html, url)`, then `WebCapture.save`, unchanged but for the comment, the tags and the title.
- **Selection:** the same conversion to Markdown without looking for the article. The import from Evernote needs exactly that entry too (FR-11.16): written once.
- **Images** are left out, as in FR-9.8. Keeping them is a later step for both ways at once (FR-9.16).

### 5.3 Text from outside must not make links and tags

A page's text can hold `[[…]]`, `((…))` and `#word`, which Cephal reads as a link, a reference and a tag. Until 2026-12-26 the capture let some through (`[[Home]]` in a list item or a table, `((abc-1))` and `#12` anywhere). **Corrected on 2026-12-26**, before the extension, which would have multiplied the cases: every line of text of a page, its byline, its description and its title go through `lib/web/page_syntax.dart` (`PageSyntax`), wherever they stand.

| In the page | In the note |
|---|---|
| `[[Home]]` | `[ [Home] ]` |
| `((abc-1))` | `( (abc-1) )`; a `))` that closes no reference is left alone |
| `issue #12`, `#flutter` | the same to the eye: an invisible word joiner (U+2060) follows the `#` |
| `#include` in inline code | `# include`: a space, which shows, since code is there to be copied |
| `Issue #12 [[Home]]` as the title | `Issue 12 Home`: the signs go, since a title is typed in links |

Code blocks are left alone: nothing is read in them. The address of a link leads to the same place; where it would itself make a tag (`?q=#section`), one character is percent-encoded. Notes captured before are not changed. The extension's articles and selections use the same conversion (§5.2), so they need nothing more.

## 6. Security and privacy

- **The extension asks for little:** the tab clicked (`activeTab`, `scripting`), the helper (`nativeMessaging`), the menu (`contextMenus`), its last folders (`storage`). Offering to save passwords needs to see the sign-in pages: that is an **optional** permission, asked for when the user turns that function on, so that someone who only clips never gives it.
- **For the clipper, the helper can add a clip and read three things:** the folders' names, the tags, and whether an address was already kept. It cannot read, change or delete a note. Logins follow the vault's own rules, with their confirmation in the app (`VAULT_DESIGN.md` §8.3).
- **Another program of the same user** could call the helper. It could already write in the database, which is not encrypted: nothing is gained.
- **The app lock** hides the notes on screen. Locked, the app takes in clips and answers "received", with no title, folder or tag.
- **Nothing leaves the computer.** No telemetry, no code loaded from elsewhere. No HTML is ever displayed by the app: only text goes into the notes.
- `clips/` is emptied as the clips are taken in, and is left out of the backup. `PRIVACY.md` gets a paragraph with step 2.

## 7. Steps

0. **Trial of the helper** (no feature): a helper that answers "hello", called by a test extension from Chrome and Firefox on Ubuntu, Windows and macOS, the Firefox snap included. It serves the vault as much. If the snap fails, the setting says so for that browser, and §4.1 is looked at again.
1. **In the app:** ~~the correction of §5.3~~ (done on 2026-12-26); a selection without looking for an article; the `clips/` folder; the setting and the manifests.
2. **The extension** for Chrome and Edge: article, selection, link, screenshot, folder, tags, comment. Published on their stores.
3. **Firefox.**
4. **Later** (FR-9.16): the article's images, the whole page in one file, a screenshot of the whole page or of a region, a highlighter.

The clipper is the easier half of the extension: it carries no secret. Building it first would prove the helper before passwords depend on it. The order with the vault's half is the owner's to choose (§10).

## 8. Tests

- **App:** a clip file gives the right note for each row of §3.3; the same clip twice gives one note; a damaged or half-written file is set aside and does not stop the others; clips waiting at start; the app locked; the cases of §5.3; addresses that are the same page or not.
- **Extension:** a folder of saved pages (blog, press, documentation, forum, shop, a page drawn by scripts, one with tables and code, in French and English) run through the script of §5.1, then through `ReadablePage`, compared with the expected Markdown. The same pages without the script show what the extension brings.
- **By hand before a release:** Chrome, Edge and Firefox on the three systems, the Firefox snap, the app closed, the app locked.

## 9. What changed since the first draft

| First draft | Now | Why |
|---|---|---|
| FR-9.13 to FR-9.18 | FR-9.14 to FR-9.16 | FR-9.13 is "Rename a file" |
| HTTP on `127.0.0.1`, pairing by code | native messaging | the vault's choice; the browser checks who calls; works with the app closed |
| Readability and Turndown in the extension | the app's extractor | it exists, in Dart |
| A queue in the extension | the `clips/` folder | kept on disk by the helper at once |
| `site`, `author`, `published`, `clipped`, `clip` properties | `source` alone | the shape of FR-9.8; the rest is in the text |
| The article shown in the note | folded under its link | derived text design |
| Images downloaded by the app | later | FR-9.8 leaves them out too |
| Tables as list items | tables | they exist (FR-3.24) |
| "Keep the page's text" on phones and bookmarks | removed | done in FR-9.8 |

## 10. Open questions

1. **Clipper or passwords first** in the extension. Proposed: the clipper, for the reason in §7.
2. ~~**The invisible character after `#`** (§5.3), or a visible change.~~ Answered on 2026-12-26: invisible in text, a space in inline code, no sign at all in the title. Search finds the words: the character is left out of the full-text index (FTS4, on a phone without FTS5, would take it for a letter) and of the semantic text. It is copied with ordinary text, which was judged acceptable.
3. **The snap and Flatpak browsers** (§4.3): what step 0 says.
4. **The shortcut** that is free in every browser (§3.1).
