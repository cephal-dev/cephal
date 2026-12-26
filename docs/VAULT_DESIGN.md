# Vault design (passwords and secrets)

Status: **step 1 planned for 0.8.0** (FR-11.17), decided on 2026-12-22 and started on 2026-12-23: the encryption (§4.4), the storage, the sync and the merge (§6.5) are written, and so are its screens (§7.3) and `/secret` (§7.2); the import and the export are put off. **Without a passphrase since 2026-12-23** (§5): each device keeps the key behind Face ID, a fingerprint or a code, and gives it to the next. **Step 2, filling and saving on Android, was started on 2026-12-25** (FR-11.18, §8.2). The later steps of §10 are not decided. The choices of §13 stand as proposed until the owner says otherwise.

The vault keeps passwords and other secrets, encrypted, inside Cephal, syncs them between the user's own devices like the notes, and later fills them in apps and web pages.

## 1. Goals and limits

- A login saved on one device is on the others, with no account and no server, over the sync that exists (`docs/SYNC_DESIGN.md`).
- The secrets are encrypted **at rest**, unlike the notes: in the database, the backups, the trash and the sync. Someone who takes a file of Cephal learns nothing from it: what opens it is not in any file of the app (§5).
- Nothing to remember, but a sheet to keep (§5.3), which the app insists on: it is the way out when every device is lost.
- Two devices changing the same login never lose a password (§6.3).
- Filling is offered only on the site or app the login belongs to (§8).
- The user can leave: import from and export to other managers (§9).

These are not goals: sharing with other people, organisations, a web vault, storing the vault on a server of ours, protecting an unlocked device that runs malware.

### 1.1 Compared with Bitwarden

Read on Bitwarden's pages on 2026-12-22 ([plans](https://bitwarden.com/pricing/), [items](https://bitwarden.com/help/managing-items/), [autofill](https://bitwarden.com/help/auto-fill-browser/)).

| Bitwarden | Its plan | Here |
|---|---|---|
| Logins, cards, identities, secure notes | Free | Logins and secure notes in step 1; cards later; identities not planned |
| SSH keys | Free | Not planned |
| Password generator | Free | Step 1 |
| Sync between any number of devices | Free | Step 1, on the local network only |
| Autofill in browsers, Android, iOS | Free | Steps 2 to 4 |
| Passkeys | Free | Step 5 |
| One-time codes (TOTP) | Premium | Step 1 |
| Encrypted attachments | Premium | Later |
| Health report: weak, reused | Premium | Later, computed on the device |
| Health report: exposed passwords | Premium | Not planned: it asks an online service |
| Emergency access | Premium | The recovery sheet (§5.3), on paper |
| Send, shared folders, family plan | Mixed | Not planned |
| Web vault | Free | Not planned |

## 2. What it protects against

| Threat | Protected? | How |
|---|---|---|
| A server is breached | yes | there is none |
| A backup, or a copy of the database, is stolen | yes | encryption (§4). Only the recovery key opens it, 128 random bits: there is nothing to guess |
| A phone is stolen, locked | yes, as far as its own code is | the key is in the phone's secure hardware (§5.1) |
| A computer is stolen, its session closed | yes, as far as the session's password is | the key is in the keyring, behind the vault's code (§5.2) |
| Someone uses a computer left open | partly | the vault's code, with a wait after wrong ones. Someone who copies the opened keyring can try codes on their own machine, slowly (Argon2id) |
| Someone listens on the Wi-Fi | yes | Noise, already there; and what travels is ciphertext |
| Someone picks up an unlocked phone | partly | the vault has its own lock, apart from the app lock, and locks by itself (§5.4) |
| A fake site asks for a password | yes when filling, no when copying by hand | exact matching of the site (§8.1) |
| A web page tricks the extension | reduced | nothing drawn inside the page (§8.3) |
| Malware on the device while the vault is open | **no** | no password manager can |
| A bug of ours, or a malicious dependency | reduced | standard primitives, few dependencies, an outside audit (§11) |

Not having a server removes one threat. Bitwarden also encrypts on the device before anything reaches its server, so most of the remaining work is the same for both: the device, how it opens, and the filling.

**What stays visible without the key:** that a vault exists, the number of items and versions, when they changed, and the size of each rounded up (§4.2). Not their names, sites or kinds.

## 3. Where the data lives

Sync design §7.7 asks later features to store data only in blocks, properties and content, so that devices of different versions keep syncing. The vault follows it, with three new block types:

| Type | Parent | Content (`ContentKind.value`) |
|---|---|---|
| `vault` | none | the vault header: format version, KDF settings, the wrapped keys (§4.1) |
| `vaultItem` | the vault | empty. Its id is the item's identity |
| `vaultRevision` | its item | one encrypted version of the item, never modified (§6.3) |

`vaultAccess` carries a request for the key and its answer (§6.1). `vaultRef` goes in notes (§7.2).

`SyncModel.level` goes up by one. The message format does not change.

**Older devices.** A version that does not know these types shows an unknown block at the root as a plain tile that can be deleted. So the vault can be created only when every paired device was last seen at a level that knows it; until then the page says which device to update. `hello` already carries the level; it has to be kept per device.

**The vault's id is random**, not made with `IdFactory.system`. Two devices that each create a vault before meeting would otherwise share one id, last writer would win, and the key of the other vault would be gone with everything it encrypts. With random ids both arrive whole, and each device goes on opening its own. The device of the newer one offers to **join** them: it gets the key of the older one (asked from the other device, or with its sheet) and writes the key of its own vault in it, as an item of kind `vault`. Nothing else is written: the items stay where they are, encrypted as they were, and whoever opens the older vault reads both.

The first draft encrypted the items again into the older vault and deleted the newer one. A device that had only the newer one, and changed an item meanwhile, would have written it in a vault that was gone. After joining, one sheet is enough, the older vault's; making a new one closes the sheets of both.

**What must leave the vault out.** The home list, search and its index, embeddings, tags, links and references, queries, the graph, the calendar, version history, templates, refactorings, Markdown export. `cephal.json` and the database copy of a backup hold it as ciphertext. One test walks every table and file after a full scenario and looks for the plain secrets (§12).

## 4. Encryption

Standard constructions only: AES-256-GCM and Argon2id from the RustCrypto libraries (`client/rust/`, since 2026-12-25; before, the Dart package `cryptography`, which still does the HKDF and gives the same bytes where the library is missing), and available natively on every platform, because the filling services of Android and iOS read the vault without Flutter (§8).

### 4.1 Keys

```
recovery key ── HKDF ──► key B ─► wraps the vault key (random, 256 bits), in the header
Face ID, fingerprint ───► the system gives the vault key back          (a phone, §5.1)
code ── Argon2id, HKDF ─► key C ─► wraps the vault key, in the keyring (a computer, §5.2)
another device ── X25519 ► key G ─► wraps the vault key, for that device (§6.1)

vault key ── HKDF (salt of the revision) ─► key of one revision
```

- The **vault key** is random and made once. Changing a code or the recovery sheet wraps it again; no item is touched.
- Only B is in the header, which syncs and is in the backups. What a device keeps stays on it.
- **Argon2id** for the codes, 64 MiB, 3 passes, 1 lane, a random 16-byte salt; the settings are kept next to what they protect, so they can be raised later. OWASP asks for at least 19 MiB and 2 passes; Bitwarden uses 32 MiB and 6. On the development computer: 0.25 s in Rust, against 1.2 s before with the package's Dart code, compiled.
- A new recovery sheet does not close old backups: they open with the old one. To shut out someone who had it, or a lost device, the vault key itself must be replaced (**rotation**): a new key, every item encrypted again, the old key kept wrapped by the new one so that revisions written meanwhile by an offline device still open. Every envelope names its key from the first version, so rotation can come in a later step without a new format.

### 4.2 One revision

```
version (1 byte) | key id (8) | salt (32) | nonce (12) | AES-256-GCM ciphertext and tag
```

- The key is `HKDF-SHA256(vault key, salt)`, new for each revision, so a nonce can never repeat under one key.
- The associated data holds the format version, the vault's id, the item's id and the revision's id: a ciphertext moved to another item does not open.
- The plaintext is JSON, padded to a multiple of 256 bytes so that its length does not tell the password's.
- AES-GCM rather than the ChaCha20-Poly1305 of the sync: CryptoKit, Android and browsers all have it, on every version we support.
- Opening 1 000 items of 512 bytes takes 115 ms on the development computer, so the whole vault is opened at unlock and searched in memory.

A person who can write to the files can still put an older copy of the whole vault back. That is not detected.

### 4.3 In memory

Opened items and the vault key stay in memory only while the vault is open. Dart cannot erase a string for certain, so locking drops the references and no more; this is a stated limit. Secrets never go to logs, error messages, `shared_preferences` or the state restored by the system.

### 4.4 As written

`client/lib/vault/`: `vault_crypto.dart` (one revision), `vault_header.dart` (the header), `recovery_key.dart`, `vault_kdf.dart` (the codes), `device_keys.dart` (§5), `vault_grant.dart` (§6.1). The vectors of `client/test/vault/vectors.json` are made by `client/tool/vault/vectors.py`, written apart from this document with OpenSSL and the reference Argon2: Dart gives the same bytes, and Kotlin and Swift will read the same file.

- **HKDF** is SHA-256; its `info` names the use: `cephal vault key id v1` (8 bytes, the key id of §4.2), `cephal vault revision v1` (with the revision's salt), `cephal vault wrap recovery v1` (of the 16 bytes), `cephal vault device code v1` (of the Argon2id output), `cephal vault grant v1` (of the X25519 secret, salted with the two public keys).
- **Associated data of a revision:** `cephal vault revision v1`, the vault's id, the item's, the revision's, each after its length on 4 bytes, so that no two places give the same bytes.
- **Associated data of a wrapped key:** `cephal vault header v1|<vault id>|<key id in hex>|recovery`; `cephal vault grant v1|<vault id>|<key id>|<device id>`; `cephal vault device code v1|<vault id>`.
- **Padding:** the length of the text on 4 bytes, the text, zeros.
- **The header** is JSON: `format`, `vault`, `key`, `recovery` (`nonce`, `box`).
- **A code** is taken without the spaces at its ends, several spaces as one, and an accent typed apart from its letter joined to it (Latin letters): two keyboards must not give two codes. Settings of Argon2id under OWASP's minimum, or over 512 MiB, are refused.
- **The recovery key** is 26 letters of Crockford's base 32 and 2 of check (10 bits of SHA-256), printed as 7 groups of 4; `O`, `I`, `L`, small letters and spaces are read as meant.

## 5. Opening it, and not losing it

There is **no passphrase**. The first draft had one, as managers that open from any computer with an account need. Cephal has no account and its devices already know each other: a sentence to type every day, and forgotten one day, brought more trouble than protection (decided on 2026-12-23). A stolen backup is safer for it, since nothing in it can be guessed.

### 5.1 On a phone

The vault opens with Face ID, the fingerprint, or the phone's own code when they do not work, as Apple's Passwords app does. The question is not only asked: the key is kept by the system under that condition, in the Keychain or the Keystore, and a program that skips the question gets nothing.

| Platform | How |
|---|---|
| iOS | a Keychain item with `userPresence`, `whenPasscodeSetThisDeviceOnly`: never in a backup of the phone, erased if its code is removed |
| Android | a Keystore key that needs a strong biometric or the phone's code |

A phone with no code of its own uses the vault's code (§5.2). A phone that lost the key (its code removed, a backup restored on a new phone) asks another device again.

### 5.2 On a computer

A **code** chosen by the user, 6 characters at least. It wraps the vault key in the keyring of the system (libsecret, the Keychain, Windows' own), which opens with the user's session: Cephal's files alone, even with the code, open nothing. After five wrong codes, a wait of 30 seconds, doubled each time up to 15 minutes, kept when the app is quit.

On a Linux desktop without a keyring there is no safe place: the vault says so rather than put the key in a file. Touch ID and Windows Hello can come later.

### 5.3 The recovery sheet

There is no server and nobody to reset anything. **With every device and the sheet lost, the vault is lost.** So creating a vault has a step that cannot be missed: a page to print or save, with the recovery key (128 random bits, as letters), and what to do with it. The app asks for a few of its letters before going on. A new sheet can be made at any time, which closes the one before. The sheet also serves as emergency access: it can be given to someone, or put in a safe.

**No QR code** (decided on 2026-12-24, it was in the first draft). Cephal has no scanner, so it would be read by the phone's own camera, which offers to look a text up on the web: one tap would send the key to a search engine. Instead, a phone takes a photo of the sheet, reads the letters on the device and deletes the photo; the two check letters tell a letter read wrong, which can then be corrected.

The recovery key opens the vault, not the data: a device or a backup is needed too. While the vault is on one device only, with no other paired and no backup written outside the app's storage, the vault page says so: "This vault is only on this device. If you lose it, you lose your passwords." The default automatic backup (FR-11.8) stays on the same device and does not count.

### 5.4 Locking

The vault locks after 5 minutes without use (1, 5, 15 or 60), when the app lock locks, when the computer sleeps, and with a button. A copied password leaves the clipboard after 30 seconds if it is still there, and is marked sensitive where the system allows it (Android, Windows, macOS). The screen is hidden from captures on Android while a secret is shown (`cephal/secure_window` exists).

## 6. Sync

### 6.1 New devices

The vault reaches a paired device as ciphertext, like any block, and shows there as "on another device". It asks for the key; a device where the vault is open shows "*Phone* asks to open the vault", and its user allows it. Nothing is typed.

The key is sealed for the **public key learnt at pairing**, checked then by the six digits on both screens, never for one that came with the request: a request made up by another device gives nothing. The request and the answer are a block (`vaultAccess`, one per device, under the vault), so they need no new message, and pass through a third device when the two never meet. The answer is erased once used; a request is forgotten after 7 days. The receiving device takes only a key that is the vault's (its key id).

"Forget this device" stops the sync; it does not erase the copy the device holds. For a lost device the app says so and offers the rotation (§4.1), and the list of logins to change first.

### 6.2 What the sync cannot do

A password saved at the office reaches the home computer when both are on the same network. For notes this is a wait; for a password it can block a login. "Sync away from home" (`TODO.md` §0) matters more once the vault exists.

### 6.3 Two devices change the same item

The sync cannot merge what it cannot read, and "last change wins" would silently drop a new password. So **a revision is never modified**: saving an item adds a `vaultRevision` that names the ones it follows.

- One revision that no other follows: it is the item.
- Two: they were made apart. Once the vault is open, the app merges them field by field from their common ancestor. If both changed the **password**, the later one is shown, and the item says "Another password was saved on *Phone* on 3 January", with both until the user chooses.
- Deleting is a revision too, so an edit made elsewhere at the same time brings the item back (FR-12.6). A deleted item stays 30 days in the vault's own trash, then its blocks go.
- Old revisions are the password history. The last 10 are kept, and any younger than 30 days.

### 6.4 Restoring a backup

The restored vault merges with the peers' (sync design §8.3). Revisions add up. The header is one value, and the restored one may be of an older sheet: a peer's newer header wins, and with no peer the old sheet opens it (tested). On the same device the key is still in its keyring, and nothing is asked.

### 6.5 As written

`vault_store.dart` (the blocks, ciphertext only), `vault_item.dart` (an item made of its versions), `vault.dart` (`Vault`: made, opened, locked, changed, given to another device). `SyncModel.level` 9.

- **A version** is JSON: `after` (the ids it follows), `at`, `device`, `deleted`, `data`. `data` is a list of named fields; those a version of Cephal does not know are kept.
- **The merge is never written by itself.** Two devices that both wrote it would each make a new version, and so on without end. It is computed at each opening, the same on every device, and settled by the next change the user makes, which follows all the versions there are.
- **Without a common version** (erased with the old ones), every field takes the latest value that is not empty, and the other passwords are shown.
- **`at` is never earlier than what the version follows,** also on a device whose clock is late.
- **A version that does not open** (damaged, or of a newer Cephal) is left out and counted; nothing is erased because of it.
- Vault blocks are not taken for lost blocks (`repairOrphans`): a version whose item is gone stays hidden.

Tests (`client/test/vault/`): three devices with changes, deletions and syncs at random end with the same vault and every password ever set (`CEPHAL_VAULT_FUZZ_ROUNDS` for more rounds); the secrets are looked for in every table and file of two devices, a backup and an export, next to a plain text that must be found there.

## 7. Using it

### 7.1 The vault page

Reached from the side menu on wide windows, and from a lock icon in the bar of the home screen on phones (at the root only: in a folder its name needs the room). A search field, the list of items (name, user name, a letter as icon: a site's real icon would be fetched from the network and tell which accounts exist), and an add button.

An item shows its fields with labelled buttons, "Copy" and "Show", all reachable by touch and laid out for 390 × 844. A one-time code shows its seconds left. Adding a login starts with a generated password already filled in.

Global search finds nothing from the vault. Once there is one, "Search … in the vault" comes after the notes found, and opens the vault on the same words.

### 7.2 A secret in a note

`/secret` puts a card in a note: a Wi-Fi code, a licence key. The block (`vaultRef`) holds **only the id** of a vault item; the secret itself is in the vault. One mechanism, one encryption, and the note's text, history and exports hold nothing. The card shows `••••••` with "Show" and "Copy", and opens the vault when it is locked. Deleting the card leaves the item in the vault, and says so. The item's name is not shown either while the vault is locked. A Markdown export writes `(secret in the Cephal vault)`. When the vault locks, the card hides the secret and the note stays open.

### 7.3 As written

`client/lib/components/vault/`: `vault_page.dart` (made, asked for, opened, the list), `vault_sheet_page.dart` (the sheet, then one of its groups typed back; put off, the page asks for it until it is done), `vault_item_page.dart`, `vault_editor_page.dart` (with the generator), `vault_settings_page.dart` (the code, a new sheet, the vault's trash), `vault_widgets.dart` (`VaultFrame`, around each page: leaves when the vault locks, hides it from the recent apps and screenshots). In `client/lib/vault/`: `one_time_code.dart` (RFC 6238), `password_generator.dart`, `recovery_sheet.dart` (the PDF, written by hand: no library sees the key), `vault_clipboard.dart`, `vault_auto_lock.dart`.

- A vault can be made only once every paired device was seen with a data level that knows it (`SyncModel.peersUnder`); the page names those to update.
- The clipboard is cleared by Cephal after 30 seconds if it still holds the secret; on iOS by the system itself, which also keeps it from the user's other devices. An app closed meanwhile does not clear it on the other systems.
- The vault locks after 5 minutes, or 1, 15 or 60 as set on the device. It does not lock when a computer sleeps, but the time counts.

## 8. Filling

### 8.1 Which login for which site

This rule is the protection against fake sites, so it is one tested function, shared by every platform through the same table of cases.

- Same **registrable domain**, read with the Public Suffix List shipped with the app: a login for `accounts.example.com` is offered on `example.com`, never on `example.com.evil.net` nor on another customer of `github.io`. An item can ask for the exact host.
- `https` saved, `http` shown: not offered.
- Nothing is filled without a gesture, nor in a frame from another domain.
- No match: nothing is offered. The user can search the vault, and is told which site the login belongs to before filling it elsewhere.

### 8.2 Phones

**Android** (8.0 and later). An `AutofillService` in Kotlin, which reads the form and knows nothing of the vault; the vault opens over the app or the browser, in a screen of Cephal's own. Chrome uses the service natively since version 135, once the user turns on "Autofill using another service" in Chrome's settings ([announcement](https://android-developers.googleblog.com/2025/02/chrome-3p-autofill-services-update.html)): a guided page takes the user through both settings. The site a browser announces is believed only from known browsers, recognised by their signing certificate. For an app, the link between the app and a login is confirmed by the user the first time, then kept with the app's certificate; checking the site's published link would need the network.

**iOS and macOS.** A credential provider extension in Swift, a program apart from the app, with its own entitlement. It has about 120 MB in all by the [measure of KeePassium](https://support.keepassium.com/kb/autofill-memory/), Apple giving no figure: too little to start Flutter. It opens the vault with the biometric key (§5.1), and sends to the app when this device does not have it. Suggestions above the keyboard mean giving iOS the sites and user names (never the passwords): the user is told when turning filling on.

**What the extension of iOS will read.** Not the database: a file, `vault.fill`, that the app writes at each change of the vault, with one encrypted entry holding only what filling needs, in the shared app group, which exists for the share extension. A login saved there goes to a second encrypted file that the app takes in when it next opens. Since iOS 26.2 a password manager can also be asked to save what was typed; before, it can only fill. Known from other projects' notes so far, to check in Apple's documentation.

The first draft had the same file on Android. It is not needed: there, the screen over the app can run Flutter, so it opens the vault with the code that exists. No second implementation of the encryption, no copy of the logins, and a password changed is recognised at once.

#### As written on Android

In `client/android/app/src/main/kotlin/fr/cephal/cephal/vault/`:

- `LoginForm.kt`: which fields of a screen are a login, without anything of Android, so tested on a computer (`src/test`). What the app or the page says of its fields first (`autofillHints`, `autocomplete`), then the kind of field, then its name. A one-time code, a card, a search are left alone. An e-mail field alone is not a login, unless it says so.
- `ScreenReader.kt`: the fields as Android describes them, and the site of the part of the page they are in.
- `VaultAutofillService.kt`: answers with one line, "Fill with Cephal", the same whether or not there is a login: nothing about the vault is said before it opens. Asks Android to offer to save what is typed.
- `Caller.kt`, `KnownBrowsers.kt`: who asks, by its signature. The browsers are those of [the list Google publishes](https://www.gstatic.com/gpm-passkeys-privileged-apps/apps.json) for passkeys.
- `VaultFillActivity.kt`: the screen, in a Flutter engine of its own with three plugins (secure storage, database, settings). The engine is kept while the vault is open and goes when it locks, by the time set for the app (§5.4).

In `client/lib/vault/fill/`: `site.dart` (§8.1), `fill.dart` (`FillTarget`, what matches; `SavePlan`, what to change), `fill_store.dart`, `fill_host.dart`, `fill_app.dart` (the start of that engine, `vaultFill` in `main.dart`), `fill_service.dart` (the settings). The screen is `components/vault/vault_fill_page.dart`.

- **One login for the place:** it is filled as soon as the vault opens. Several, or none: a list, and a search in the whole vault. Asked twice for the same fields within two minutes, it shows the list: the first was not the right one. A site that asks for the name, then for the password on the next page, gets the same login twice without a question.
- **A login of another site** is filled after a warning that names both, and never remembered for that site. For an app, "Fill and remember" links the login to the app (`apps`: package, certificate, name).
- **A site is believed** from a known browser, when the part of the page that asks is of the same site as the page. Otherwise the screen says why it has a doubt, offers nothing by itself, and only the search gives a login.
- **What was typed:** already in the vault, nothing is asked. Else a new login, or the change of one of the place's, suggested when the user name is the same. The password before stays in the item's history.
- **What was typed never leaves Cephal's process:** Android's intent carries a number, and the password waits in memory for the screen. If Android stops the process meanwhile, it is lost, and not saved.
- **Two writers.** The screen reads the database with a connection of its own. When the app is running, the app writes for it, so that saving a note is never refused because of the vault; what goes from one to the other is encrypted. Else it writes itself, and waits for a background sync.
- After an update of Cephal that changes the database, the app must be opened once before.

Not done: the suggestion in the keyboard itself (the line is under the field), an offer to make a password when signing up, "never for this app", one-time codes, asking a login for the exact host only.

### 8.3 Computers

A browser extension (Chrome and Edge, then Firefox) that holds **no secret**. It asks a small helper program for the logins of the current page, through the browsers' [native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging); the helper asks the running app over a local socket; the app applies §8.1 and answers for that site only. The first connection is confirmed in the app. The same extension and helper also keep web pages as notes (FR-9.14, `docs/WEB_CLIPPER_DESIGN.md`); seeing the sign-in pages, to offer to save, is an optional permission, asked for when that function is turned on. If the app is closed or the vault locked, the extension says so and opens it.

Two known traps:

- **Clickjacking.** In August 2025 eleven managers' extensions were shown to leak secrets because the menus they draw inside web pages could be hidden under something the user clicks ([CERT/CC VU#516608](https://kb.cert.org/vuls/id/516608)). Ours draws nothing in the page: it fills from its own button in the toolbar, or a keyboard shortcut. One click more, and the attack has nothing to aim at.
- **Packaged browsers on Linux.** Ubuntu's Firefox is a snap, and other systems ship browsers as Flatpaks. Native messaging goes through a portal there and is known to be fragile. To try before promising anything on Linux.

Safari needs an extension of its own, and comes last if at all. On macOS the credential provider of §8.2 may be enough.

### 8.4 Passkeys

Android 14 and later and iOS let a third-party app provide them, through the same services as above. A passkey is one more field of a login, but signing for a site is new security code, so it comes after passwords have been in use for a while.

## 9. Coming in and going out

- **Import:** Bitwarden's `.json`, and the `.csv` of Bitwarden, Chrome and Firefox. A summary first (new, duplicates, what is not taken), then one step, all or nothing. These files hold every password in clear: once done, the app offers to delete the file and says that a synced or backed-up folder may keep a copy.
- **Export:** the same `.json` as Bitwarden, readable elsewhere, after opening the vault again and a warning. Backups already hold the encrypted vault.
- `docs/FORMATS.md` §6 describes the header, the revisions and how to open them without the app, and a small script in the repository does it (`client/tool/vault/open_vault.py`). A vault that only Cephal can open would break FR-11.7.

## 10. Steps

Each is useful alone, and each can be the last.

1. **The vault.** Encryption, recovery sheet, biometrics or a code, the key given from device to device, logins and secure notes, generator, one-time codes, `/secret`, sync, import and export.
2. **Android filling and saving** (2026-12-25, in progress). Then several weeks of real use before going on.
3. **Browser extension,** Chrome first, on the systems where §8.3 works.
4. **iOS and macOS filling.**
5. **Passkeys, key rotation, cards, health report, attachments.** Rotation comes earlier if the audit asks for it.
6. **Outside audit,** then the word "beta" goes.

Step 1 starts with a trial of a few pieces: the keystore bound to biometrics on Android and iOS, and AES-GCM read by Kotlin and Swift from the same test vectors.

## 11. What it commits us to

- **Trust.** Until an outside audit, the vault is marked beta, and the app advises keeping another copy of important passwords. The audit costs money; no price was looked up.
- **Upkeep.** Three native services and an extension follow the changes of Android, iOS, Chrome and Firefox. A browser update that breaks filling is urgent in a way a note-taking bug is not.
- **Security reports.** A `SECURITY.md` with a private way to report a flaw, and the means to publish a fix quickly on every store.
- **Policy.** `PRIVACY.md` and the store pages change: the app then handles credentials.
- **Time.** Steps 2 to 4 cost more than step 1 and add nothing to the notes.

## 12. Tests

- Encryption against published vectors, and one shared set of vectors read by Dart, Kotlin, Swift and the script of §9.
- A changed byte, a wrong key, a revision moved to another item: refused, never a crash or a half-read item.
- **No leak:** after creating, editing, syncing, deleting, backing up and exporting, the plain secrets are looked for in every table, file and log.
- Sync: three replicas with random saves, deletes and restores; no password ever saved is missing from the history within its limits.
- Site matching: one table of cases, run on every platform.
- On real devices: Chrome and apps on Android, Safari and apps on iOS, each browser on each system.

## 13. Choices proposed

| # | Question | Proposed |
|---|---|---|
| 1 | Is the vault wanted now? | **Decided on 2026-12-22:** step 1 in 0.8.0; filling is decided once it is in use |
| 2 | Where does it live? | In Cephal, as encrypted blocks. A separate app would isolate it better but would need pairing and syncing twice |
| 3 | What opens it? | **Decided on 2026-12-23:** Face ID, the fingerprint or the phone's code; a code on a computer; the recovery sheet. No passphrase |
| 4 | A passphrase, for those who want one? | Not now. The header could hold another way in without a new format |
| 5 | One-time codes in the same vault as the passwords? | Yes. Both factors are then in one place, which the app says; it is still better than no second factor |
| 6 | `/secret` in step 1? | Yes: it is what a dedicated manager does not offer |
| 7 | Audit | Before removing "beta", not before trying it ourselves |
