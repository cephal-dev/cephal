#!/usr/bin/env python3
"""Makes client/test/vault/vectors.json, the test vectors of the vault.

Written from docs/VAULT_DESIGN.md §4 with other libraries than the app's
(OpenSSL through `cryptography`, the reference libargon2), so that the two
check each other. Dart, Kotlin and Swift read the same file.

    python3 tool/vault/vectors.py > test/vault/vectors.json
"""
import ctypes
import ctypes.util
import base64
import hashlib
import json
import struct

from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.asymmetric.x25519 import (
    X25519PrivateKey, X25519PublicKey)
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

_argon2 = ctypes.CDLL(ctypes.util.find_library("argon2") or "libargon2.so.1")
_argon2.argon2id_hash_raw.argtypes = [
    ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32,
    ctypes.c_char_p, ctypes.c_size_t, ctypes.c_char_p, ctypes.c_size_t,
    ctypes.c_void_p, ctypes.c_size_t]


def argon2id(password: bytes, salt: bytes, m: int, t: int, p: int) -> bytes:
    out = ctypes.create_string_buffer(32)
    code = _argon2.argon2id_hash_raw(
        t, m, p, password, len(password), salt, len(salt), out, 32)
    assert code == 0, code
    return out.raw


def hkdf(key: bytes, info: str, salt: bytes = b"", length: int = 32) -> bytes:
    return HKDF(hashes.SHA256(), length, salt or None, info.encode()).derive(key)


def fixed(name: str, length: int) -> bytes:
    """Bytes that look random and are the same at each run."""
    return hashlib.shake_256(name.encode()).digest(length)


def b64(data: bytes) -> str:
    return base64.b64encode(data).decode()


def joined(*parts: str) -> bytes:
    return b"".join(struct.pack(">I", len(p.encode())) + p.encode() for p in parts)


def pad(data: bytes) -> bytes:
    data = struct.pack(">I", len(data)) + data
    return data + bytes(-len(data) % 256)


ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"


def recovery_letters(key: bytes) -> str:
    number = int.from_bytes(key, "big") << 2
    letters = "".join(ALPHABET[number >> 5 * i & 31] for i in range(25, -1, -1))
    check = int.from_bytes(hashlib.sha256(key).digest()[:2], "big") >> 6
    letters += ALPHABET[check >> 5] + ALPHABET[check & 31]
    return "-".join(letters[i:i + 4] for i in range(0, 28, 4))


vault = "5b0c1f8e-1111-4222-8333-444455556666"
vault_key = fixed("vault key", 32)
key_id = hkdf(vault_key, "cephal vault key id v1", length=8)

# Revisions -------------------------------------------------------------------
revisions = []
for i, text in enumerate([
    "",
    '{"type":"login","name":"Exemple","password":"Pa$$w0rd é 🔑"}',
    "x" * 252,  # fills one block of padding exactly
    "y" * 253,  # one byte more: two blocks
]):
    item, revision = f"item-{i}", f"revision-{i}"
    salt, nonce = fixed(f"salt {i}", 32), fixed(f"nonce {i}", 12)
    sealed = AESGCM(hkdf(vault_key, "cephal vault revision v1", salt)).encrypt(
        nonce, pad(text.encode()),
        joined("cephal vault revision v1", vault, item, revision))
    revisions.append({
        "item": item, "revision": revision, "text": text,
        "salt": b64(salt), "nonce": b64(nonce),
        "envelope": b64(b"\x01" + key_id + salt + nonce + sealed),
    })

# Header ----------------------------------------------------------------------
recovery = fixed("recovery key", 16)


def wrapped(name: str, key: bytes, aad: str) -> dict:
    nonce = fixed(f"wrap {name}", 12)
    return {"nonce": b64(nonce),
            "box": b64(AESGCM(key).encrypt(nonce, vault_key, aad.encode()))}


header = {
    "format": 1,
    "vault": vault,
    "key": key_id.hex(),
    "recovery": wrapped(
        "recovery", hkdf(recovery, "cephal vault wrap recovery v1"),
        f"cephal vault header v1|{vault}|{key_id.hex()}|recovery"),
}

# The key given to another device ---------------------------------------------
device_private = fixed("device", 32)
device_public = X25519PrivateKey.from_private_bytes(
    device_private).public_key().public_bytes_raw()
device_id = hashlib.sha256(device_public).hexdigest()[:16]
ephemeral = X25519PrivateKey.from_private_bytes(fixed("ephemeral", 32))
ephemeral_public = ephemeral.public_key().public_bytes_raw()
shared = ephemeral.exchange(X25519PublicKey.from_public_bytes(device_public))
grant = {
    "to": device_id,
    "vault": vault,
    "key": key_id.hex(),
    "ephemeral": b64(ephemeral_public),
    **wrapped(
        "grant", hkdf(shared, "cephal vault grant v1",
                      ephemeral_public + device_public),
        f"cephal vault grant v1|{vault}|{key_id.hex()}|{device_id}"),
}

print(json.dumps({
    "vault": vault,
    "vaultKey": b64(vault_key),
    "keyId": key_id.hex(),
    "revisions": revisions,
    "header": json.dumps(header, separators=(",", ":")),
    "devicePrivateKey": b64(device_private),
    "grant": grant,
    "recoveryKey": b64(recovery),
    "recoveryLetters": recovery_letters(recovery),
    "argon2id": [
        {"password": p, "salt": b64(fixed(f"a{i}", 16)), "m": m, "t": t, "p": l,
         "key": b64(argon2id(p.encode(), fixed(f"a{i}", 16), m, t, l))}
        for i, (p, m, t, l) in enumerate([
            ("correct horse battery staple", 19 * 1024, 2, 1),
            ("été à Noël", 32 * 1024, 3, 1),
            ("two lanes", 19 * 1024, 2, 2),
        ])
    ],
}, ensure_ascii=False, indent=1))
