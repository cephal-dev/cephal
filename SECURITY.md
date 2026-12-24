# Security

Cephal keeps notes in clear on the device, and passwords in an encrypted vault. A flaw in either matters: thank you for telling us.

## Reporting a flaw

**Do not open a public issue** for something that could be used against people. Report it privately: [Security › Report a vulnerability](https://github.com/cephal-dev/cephal/security/advisories/new). Only the maintainers see it.

Please say:

- the version and the system;
- what an attacker needs (the file of a backup, the same Wi-Fi, an unlocked phone…) and what they get;
- the steps, with made-up data. Never send your real notes, your vault, its recovery key or a backup.

Cephal is maintained by a very small team: there is no guaranteed delay and no reward. A confirmed flaw is fixed in the next version, for every system, and told in its release notes, with your name if you wish.

## What is protected, and what is not

| | |
|---|---|
| The vault | Encrypted on disk, in the backups and in the sync. How, and against what: [`docs/VAULT_DESIGN.md`](docs/VAULT_DESIGN.md) §2 and §4, and the format in [`docs/FORMATS.md`](docs/FORMATS.md) §6 |
| The sync | Encrypted between paired devices, on the local network only: [`docs/SYNC_DESIGN.md`](docs/SYNC_DESIGN.md) §7 |
| The app lock | Keeps someone who holds the device out of the app. It does not encrypt the notes |
| The notes, attachments and backups | **Not encrypted** by Cephal: whoever reads the files reads them. This is a stated choice, not a flaw |

No outside audit of the vault has been made. Until then it is marked as new in the app, which advises keeping another copy of important passwords.

Malware on a device where the vault is open is out of reach of any password manager, this one included.

## Versions

Fixes go to the latest version only: [releases](https://github.com/cephal-dev/cephal/releases).
