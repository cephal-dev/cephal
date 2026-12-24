#!/usr/bin/env python3
"""Opens a Cephal vault without Cephal (docs/FORMATS.md §6).

    python3 open_vault.py cephal-backup-2027-01-01.zip
    python3 open_vault.py cephal.json
    python3 open_vault.py pkm_database.db

It asks for the key of the recovery sheet and prints every item as JSON, in
clear: do not send the output to a file you do not mean to keep. It only reads
what it is given. Needs Python 3.8 and `pip install cryptography`.

Written from the document, not from Cephal's code.
"""
import base64
import getpass
import hashlib
import json
import os
import sqlite3
import struct
import sys
import tempfile
import zipfile

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


def hkdf(key, info, salt=None, length=32):
    return HKDF(hashes.SHA256(), length, salt, info.encode()).derive(key)


def joined(*parts):
    return b"".join(struct.pack(">I", len(p.encode())) + p.encode() for p in parts)


def recovery_key(text):
    """The 16 bytes of the 28 letters of the sheet."""
    letters = "".join(c for c in text.upper() if not c.isspace() and c != "-")
    letters = letters.translate(str.maketrans("OIL", "011"))
    if len(letters) != 28 or any(c not in ALPHABET for c in letters):
        sys.exit("The key has 28 letters and digits.")
    number = 0
    for c in letters[:26]:
        number = number << 5 | ALPHABET.index(c)
    key = (number >> 2).to_bytes(17, "big")[1:]
    check = int.from_bytes(hashlib.sha256(key).digest()[:2], "big") >> 6
    if number & 3 or number >> 130 or letters[26:] != (
            ALPHABET[check >> 5] + ALPHABET[check & 31]):
        sys.exit("A letter of the key is wrong.")
    return key


def blocks_of_json(text):
    """Every block of a cephal.json: id, parent, type, content."""
    out = []

    def walk(blocks, parent):
        for b in blocks:
            out.append((b["id"], parent, b.get("type"), b.get("content") or ""))
            walk(b.get("children", []), b["id"])

    walk(json.loads(text)["blocks"], None)
    return out


def blocks_of_database(path):
    db = sqlite3.connect(path)
    try:
        return db.execute(
            "SELECT b.id, b.parent_id, b.type, coalesce(c.content, '') "
            "FROM block b LEFT JOIN block_content c ON c.block_id = b.id"
        ).fetchall()
    finally:
        db.close()


def read(path):
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as archive:
            if "cephal.json" in archive.namelist():
                return blocks_of_json(archive.read("cephal.json"))
            with tempfile.TemporaryDirectory() as folder:
                name = archive.extract("pkm_database.db", folder)
                return blocks_of_database(name)
    with open(path, "rb") as f:
        if f.read(15) == b"SQLite format 3":
            # A copy: opening a database can write next to it.
            with tempfile.TemporaryDirectory() as folder:
                copy = os.path.join(folder, "copy.db")
                with open(path, "rb") as a, open(copy, "wb") as b:
                    b.write(a.read())
                return blocks_of_database(copy)
    with open(path, encoding="utf-8") as f:
        return blocks_of_json(f.read())


def open_revision(vault, key, item, revision, envelope):
    """The JSON of one version of an item, None when it does not open."""
    data = base64.b64decode(envelope)
    if data[0] != 1 or data[1:9] != hkdf(key, "cephal vault key id v1", length=8):
        return None
    salt, nonce, box = data[9:41], data[41:53], data[53:]
    try:
        padded = AESGCM(hkdf(key, "cephal vault revision v1", salt)).decrypt(
            nonce, box, joined("cephal vault revision v1", vault, item, revision))
    except InvalidTag:
        return None
    length = struct.unpack(">I", padded[:4])[0]
    return json.loads(padded[4:4 + length])


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    blocks = read(sys.argv[1])
    vaults = {id: json.loads(content)
              for id, _, type, content in blocks if type == "vault"}
    if not vaults:
        sys.exit("There is no vault in this file.")
    typed = getpass.getpass("Key of the recovery sheet: ") \
        if sys.stdin.isatty() else sys.stdin.readline()
    recovery = hkdf(recovery_key(typed), "cephal vault wrap recovery v1")

    # The vault of this sheet, then those joined to it, whose keys it holds.
    todo = []
    for id, header in vaults.items():
        wrapped = header["recovery"]
        try:
            todo.append((id, AESGCM(recovery).decrypt(
                base64.b64decode(wrapped["nonce"]),
                base64.b64decode(wrapped["box"]),
                f"cephal vault header v1|{id}|{header['key']}|recovery".encode())))
        except InvalidTag:
            continue
    if not todo:
        sys.exit("This sheet does not open this vault.")

    opened, items, unreadable = set(), [], 0
    while todo:
        vault, key = todo.pop()
        if vault in opened:
            continue
        opened.add(vault)
        for item, parent, type, _ in blocks:
            if type != "vaultItem" or parent != vault:
                continue
            versions = {}
            for id, of, kind, content in blocks:
                if kind != "vaultRevision" or of != item:
                    continue
                version = open_revision(vault, key, item, id, content)
                if version is None:
                    unreadable += 1
                else:
                    versions[id] = version
            followed = {a for v in versions.values() for a in v["after"]}
            # Several when two devices changed the item apart: all are given.
            last = sorted((v for id, v in versions.items() if id not in followed),
                          key=lambda v: -v["at"])
            live = [v for v in last if not v.get("deleted")]
            if not last:
                continue
            data = (live or last)[0]["data"]
            if data.get("kind") == "vault":
                todo.append((data["vault"], base64.b64decode(data["key"])))
                continue
            shown = dict(data)
            if not live:
                shown["deleted"] = True
            if len(live) > 1:
                shown["alsoSavedApart"] = [v["data"] for v in live[1:]]
            old = {v["data"].get("password") for v in versions.values()}
            old -= {v["data"].get("password") for v in last} | {None}
            if old:
                shown["olderPasswords"] = sorted(old)
            items.append(shown)

    items.sort(key=lambda i: i.get("name", "").lower())
    print(json.dumps(items, ensure_ascii=False, indent=2))
    if unreadable:
        print(f"{unreadable} versions did not open.", file=sys.stderr)


if __name__ == "__main__":
    main()
