# Vault design (passwords and secrets)

Status: **step 1 planned for 0.8.0** (FR-11.17), decided on 2026-12-22 and started on 2026-12-23: the encryption (§4.4), the storage, the sync and the merge (§6.5) are written; there is no screen yet. The later steps of §10 (filling, passkeys) are not decided. The choices of §13 stand as proposed until the owner says otherwise.

The vault keeps passwords and other secrets, encrypted, inside Cephal, syncs them between the user's own devices like the notes, and later fills them in apps and web pages.

## 1. Goals and limits

- A login saved on one device is on the others, with no account and no server, over the sync that exists (`docs/SYNC_DESIGN.md`).
- The secrets are encrypted **at rest**, unlike the notes: in the database, the backups, the trash and the sync. Someone who takes a file of Cephal learns nothing from it without the passphrase.
- Losing a device, or forgetting the passphrase, has a way out that was prepared beforehand and that the app insists on (§5).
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
| A backup, or a copy of the database, is stolen | yes, as far as the passphrase is strong | encryption (§4). The thief can try passphrases offline, without limit: this is why the app proposes a generated one (§5.1) |
| A phone or a computer is stolen, vault locked | yes, same condition | same |
| Someone listens on the Wi-Fi | yes | Noise, already there; and what travels is ciphertext |
| Someone picks up an unlocked phone | partly | the vault has its own lock, apart from the app lock, and locks by itself (§5.4) |
| A fake site asks for a password | yes when filling, no when copying by hand | exact matching of the site (§8.1) |
| A web page tricks the extension | reduced | nothing drawn inside the page (§8.3) |
| Malware on the device while the vault is open | **no** | no password manager can |
| A bug of ours, or a malicious dependency | reduced | standard primitives, few dependencies, an outside audit (§11) |

Not having a server removes one threat. Bitwarden also encrypts on the device before anything reaches its server, so most of the remaining work is the same for both: the device, the passphrase and the filling.

**What stays visible without the passphrase:** that a vault exists, the number of items and versions, when they changed, and the size of each rounded up (§4.2). Not their names, sites or kinds.

## 3. Where the data lives

Sync design §7.7 asks later features to store data only in blocks, properties and content, so that devices of different versions keep syncing. The vault follows it, with three new block types:

| Type | Parent | Content (`ContentKind.value`) |
|---|---|---|
| `vault` | none | the vault header: format version, KDF settings, the wrapped keys (§4.1) |
| `vaultItem` | the vault | empty. Its id is the item's identity |
| `vaultRevision` | its item | one encrypted version of the item, never modified (§6.3) |

A fourth, `vaultRef`, goes in notes (§7.2).

`SyncModel.level` goes up by one. The message format does not change.

**Older devices.** A version that does not know these types shows an unknown block at the root as a plain tile that can be deleted. So the vault can be created only when every paired device was last seen at a level that knows it; until then the page says which device to update. `hello` already carries the level; it has to be kept per device.

**The vault's id is random**, not made with `IdFactory.system`. Two devices that each create a vault before meeting would otherwise share one id, last writer would win, and the key of the other vault would be gone with everything it encrypts. With random ids both arrive whole, and the app offers to merge them: open both, encrypt the items of the newer one again into the older one, then delete the newer one.

**What must leave the vault out.** The home list, search and its index, embeddings, tags, links and references, queries, the graph, the calendar, version history, templates, refactorings, Markdown export. `cephal.json` and the database copy of a backup hold it as ciphertext. One test walks every table and file after a full scenario and looks for the plain secrets (§12).

## 4. Encryption

Standard constructions only, from the `cryptography` package the sync already uses, and available natively on every platform, because the filling services of Android and iOS read the vault without Flutter (§8).

### 4.1 Keys

```
passphrase ── Argon2id ──► key A ─┐
recovery key ── HKDF ────► key B ─┼─► each wraps the same vault key (random, 256 bits)
device keystore ─────────► key C ─┘        │
                                           └─ HKDF (salt of the revision) ─► key of one revision
```

- The **vault key** is random and made once. Changing the passphrase wraps it again; no item is touched.
- A and B are in the header and sync. C is per device, in the platform's keystore, and never leaves it (§5.2).
- **Argon2id**, 64 MiB, 3 passes, 1 lane, a random 16-byte salt; the settings are in the header, so they can be raised later. OWASP asks for at least 19 MiB and 2 passes; Bitwarden uses 32 MiB and 6. Measured on the development computer with the package's Dart code, compiled: 19 MiB × 2 passes 0.23 s, 32 MiB × 3 0.61 s, 64 MiB × 3 1.17 s. A phone is still to be measured; if it is over two seconds there, native code or 32 MiB.
- Changing the passphrase does not close old backups: they open with the old one. To shut out someone who had it, the vault key itself must be replaced (**rotation**): a new key, every item encrypted again, the old key kept wrapped by the new one so that revisions written meanwhile by an offline device still open. Every envelope names its key from the first version, so rotation can come in a later step without a new format.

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

`client/lib/vault/`: `vault_crypto.dart` (one revision), `vault_header.dart` (the keys and the passphrase), `recovery_key.dart`. The vectors of `client/test/vault/vectors.json` are made by `client/tool/vault/vectors.py`, written apart from this document with OpenSSL and the reference Argon2: Dart gives the same bytes, and Kotlin and Swift will read the same file.

- **HKDF** is SHA-256; its `info` names the use: `cephal vault key id v1` (8 bytes, the key id of §4.2), `cephal vault revision v1` (with the revision's salt), `cephal vault wrap passphrase v1` (of the Argon2id output), `cephal vault wrap recovery v1` (of the 16 bytes).
- **Associated data of a revision:** `cephal vault revision v1`, the vault's id, the item's, the revision's, each after its length on 4 bytes, so that no two places give the same bytes.
- **Associated data of a wrapped key:** `cephal vault header v1|<vault id>|<key id in hex>|passphrase` or `|recovery`.
- **Padding:** the length of the text on 4 bytes, the text, zeros.
- **The header** is JSON: `format`, `vault`, `key`, `kdf` (`name`, `m` in KiB, `t`, `p`, `salt`), `passphrase` and `recovery` (`nonce`, `box`). One with less work than OWASP's minimum, or that asks for more than 512 MiB, is refused.
- **The passphrase** is taken without the spaces at its ends, several spaces as one, and an accent typed apart from its letter joined to it (Latin letters): two keyboards must not give two passphrases.
- **The recovery key** is 26 letters of Crockford's base 32 and 2 of check (10 bits of SHA-256), printed as 7 groups of 4; `O`, `I`, `L`, small letters and spaces are read as meant.

## 5. Opening it, and not losing it

### 5.1 The passphrase

- Its own, apart from the app lock's code: four digits cannot resist offline guesses.
- The app **proposes** one, five random words in the user's language, with a button for another. The user may type their own; a weak one is refused with the reason.
- It is asked again after 1 day, 1 week, then each month even where biometrics are on, so that it is not forgotten.

### 5.2 Biometrics

`local_auth` answers yes or no: a program that skips the question gets the key all the same. For the vault, the key C is bound to the biometrics in the keystore itself.

| Platform | Key C |
|---|---|
| Android | a Keystore key that needs an authentication, through `BiometricPrompt` |
| iOS, macOS | a Keychain item with a biometric access control, in the group shared with the filling extension |
| Windows | Windows Hello, to be studied |
| Linux | none: the passphrase |

A new fingerprint or face enrolled on the device cancels C, and the passphrase is asked.

### 5.3 The recovery sheet

There is no server and nobody to reset anything. **A vault whose passphrase and recovery key are both lost is lost.** So creating a vault has a step that cannot be missed: a page to print or save, with the recovery key (128 random bits, as letters and a QR code), and what to do with it. The app asks for a few of its letters before going on. The sheet also serves as emergency access: it can be given to someone, or put in a safe.

The recovery key opens the vault, not the data: a device or a backup is needed too. While the vault is on one device only, with no other paired and no backup written outside the app's storage, the vault page says so: "This vault is only on this device. If you lose it, you lose your passwords." The default automatic backup (FR-11.8) stays on the same device and does not count.

### 5.4 Locking

The vault locks after 5 minutes without use (1, 5, 15 or 60), when the app lock locks, when the computer sleeps, and with a button. A copied password leaves the clipboard after 30 seconds if it is still there, and is marked sensitive where the system allows it (Android, Windows, macOS). The screen is hidden from captures on Android while a secret is shown (`cephal/secure_window` exists).

## 6. Sync

### 6.1 New devices

The vault reaches a paired device as ciphertext, like any block. The device opens it with the passphrase typed once, then its own biometrics.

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

The restored vault merges with the peers' (sync design §8.3). Revisions add up. The header is one value, and the restored one may hold an older passphrase: to test that a peer's newer header wins, and that with no peer the old passphrase opens it.

### 6.5 As written

`vault_store.dart` (the blocks, ciphertext only), `vault_item.dart` (an item made of its versions), `vault.dart` (`Vault`: made, opened, locked, changed). `SyncModel.level` 9.

- **A version** is JSON: `after` (the ids it follows), `at`, `device`, `deleted`, `data`. `data` is a list of named fields; those a version of Cephal does not know are kept.
- **The merge is never written by itself.** Two devices that both wrote it would each make a new version, and so on without end. It is computed at each opening, the same on every device, and settled by the next change the user makes, which follows all the versions there are.
- **Without a common version** (erased with the old ones), every field takes the latest value that is not empty, and the other passwords are shown.
- **`at` is never earlier than what the version follows,** also on a device whose clock is late.
- **A version that does not open** (damaged, or of a newer Cephal) is left out and counted; nothing is erased because of it.
- Vault blocks are not taken for lost blocks (`repairOrphans`): a version whose item is gone stays hidden.

Tests (`client/test/vault/`): three devices with changes, deletions and syncs at random end with the same vault and every password ever set (`CEPHAL_VAULT_FUZZ_ROUNDS` for more rounds); the secrets are looked for in every table and file of two devices, a backup and an export, next to a plain text that must be found there.

Not done yet: merging two vaults made apart (§3), keeping each device's level (§3), the header after a restore (§6.4).

## 7. Using it

### 7.1 The vault page

Reached from the side menu and the "More" menu, with a lock icon and the word "Vault" ("Coffre"). A search field, the list of items (name, user name, a letter as icon: a site's real icon would be fetched from the network and tell which accounts exist), and an add button.

An item shows its fields with labelled buttons, "Copy" and "Show", all reachable by touch and laid out for 390 × 844. A one-time code shows its seconds left. Adding a login starts with a generated password already filled in.

Global search finds nothing from the vault. It shows "Search in the vault" at the end of the results, which opens the vault with the same words.

### 7.2 A secret in a note

`/secret` puts a card in a note: a Wi-Fi code, a licence key. The block (`vaultRef`) holds **only the id** of a vault item; the secret itself is in the vault. One mechanism, one encryption, and the note's text, history and exports hold nothing. The card shows `••••••` with "Show" and "Copy", and opens the vault when it is locked. Deleting the card leaves the item in the vault, and says so.

## 8. Filling

### 8.1 Which login for which site

This rule is the protection against fake sites, so it is one tested function, shared by every platform through the same table of cases.

- Same **registrable domain**, read with the Public Suffix List shipped with the app: a login for `accounts.example.com` is offered on `example.com`, never on `example.com.evil.net` nor on another customer of `github.io`. An item can ask for the exact host.
- `https` saved, `http` shown: not offered.
- Nothing is filled without a gesture, nor in a frame from another domain.
- No match: nothing is offered. The user can search the vault, and is told which site the login belongs to before filling it elsewhere.

### 8.2 Phones

**Android** (8.0 and later). An `AutofillService` in Kotlin. Chrome uses it natively since version 135, once the user turns on "Autofill using another service" in Chrome's settings ([announcement](https://android-developers.googleblog.com/2025/02/chrome-3p-autofill-services-update.html)): a guided page takes the user through both settings. The site a browser announces is believed only from known browsers, recognised by their signing certificate. For an app, the link between the app and a login is confirmed by the user the first time, then kept with the app's certificate; checking the site's published link would need the network.

**iOS and macOS.** A credential provider extension in Swift, a program apart from the app, with its own entitlement. It has about 120 MB in all by the [measure of KeePassium](https://support.keepassium.com/kb/autofill-memory/), Apple giving no figure: too little to start Flutter, and tight for Argon2 at 64 MiB. It therefore opens the vault with the biometric key, and sends to the app when the passphrase is needed. Suggestions above the keyboard mean giving iOS the sites and user names (never the passwords): the user is told when turning filling on.

**What they read.** Not the database: a file, `vault.fill`, that the app writes at each change of the vault, with one encrypted entry holding only what filling needs. On iOS it is in the shared app group, which exists for the share extension. A new login saved by Android's service goes to a second encrypted file that the app takes in when it next opens.

### 8.3 Computers

A browser extension (Chrome and Edge, then Firefox) that holds **no secret**. It asks a small helper program for the logins of the current page, through the browsers' [native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging); the helper asks the running app over a local socket; the app applies §8.1 and answers for that site only. The first connection is confirmed in the app. If the app is closed or the vault locked, the extension says so and opens it.

Two known traps:

- **Clickjacking.** In August 2025 eleven managers' extensions were shown to leak secrets because the menus they draw inside web pages could be hidden under something the user clicks ([CERT/CC VU#516608](https://kb.cert.org/vuls/id/516608)). Ours draws nothing in the page: it fills from its own button in the toolbar, or a keyboard shortcut. One click more, and the attack has nothing to aim at.
- **Packaged browsers on Linux.** Ubuntu's Firefox is a snap, and other systems ship browsers as Flatpaks. Native messaging goes through a portal there and is known to be fragile. To try before promising anything on Linux.

Safari needs an extension of its own, and comes last if at all. On macOS the credential provider of §8.2 may be enough.

### 8.4 Passkeys

Android 14 and later and iOS let a third-party app provide them, through the same services as above. A passkey is one more field of a login, but signing for a site is new security code, so it comes after passwords have been in use for a while.

## 9. Coming in and going out

- **Import:** Bitwarden's `.json`, and the `.csv` of Bitwarden, Chrome and Firefox. A summary first (new, duplicates, what is not taken), then one step, all or nothing. These files hold every password in clear: once done, the app offers to delete the file and says that a synced or backed-up folder may keep a copy.
- **Export:** the same `.json` as Bitwarden, readable elsewhere, after the passphrase and a warning. Backups already hold the encrypted vault.
- `docs/FORMATS.md` describes the header, the revisions and how to open them without the app, and a small script in the repository does it. A vault that only Cephal can open would break FR-11.7.

## 10. Steps

Each is useful alone, and each can be the last.

1. **The vault.** Encryption, passphrase, recovery sheet, biometrics, logins and secure notes, generator, one-time codes, `/secret`, sync, import and export.
2. **Android filling.** Then several weeks of real use before going on.
3. **Browser extension,** Chrome first, on the systems where §8.3 works.
4. **iOS and macOS filling.**
5. **Passkeys, key rotation, cards, health report, attachments.** Rotation comes earlier if the audit asks for it.
6. **Outside audit,** then the word "beta" goes.

Step 1 starts with a trial of a few pieces: Argon2id on a real phone, the keystore bound to biometrics on Android and iOS, and AES-GCM read by Kotlin and Swift from the same test vectors.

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
- Sync: three replicas with random saves, deletes, passphrase changes and restores; no password ever saved is missing from the history within its limits.
- Site matching: one table of cases, run on every platform.
- On real devices: Chrome and apps on Android, Safari and apps on iOS, each browser on each system.

## 13. Choices proposed

| # | Question | Proposed |
|---|---|---|
| 1 | Is the vault wanted now? | **Decided on 2026-12-22:** step 1 in 0.8.0; filling is decided once it is in use |
| 2 | Where does it live? | In Cephal, as encrypted blocks. A separate app would isolate it better but would need pairing and syncing twice |
| 3 | One passphrase, or the app lock's code? | A passphrase of its own, with biometrics day to day |
| 4 | Mix a device secret into the passphrase, as 1Password does with its Secret Key? | No for now. It would make a stolen backup useless even with a weak passphrase, but it is one more thing to lose, and there is no server to give anything back. The proposed passphrase covers most of it |
| 5 | One-time codes in the same vault as the passwords? | Yes. Both factors are then in one place, which the app says; it is still better than no second factor |
| 6 | `/secret` in step 1? | Yes: it is what a dedicated manager does not offer |
| 7 | Audit | Before removing "beta", not before trying it ourselves |
