#!/usr/bin/env python3
"""Revokes the Apple Development certificates of this CI run.

Xcode's automatic signing, run with an App Store Connect API key on a fresh
runner, creates a new Apple Development certificate on every signed build,
and Apple refuses a new one once the team holds the maximum. The build sent
to TestFlight is signed again for distribution at the export, so once it is
uploaded the development certificate of the run is of no more use: this
script revokes the ones whose private key is in the runner's keychain, and
no other.

Usage: revoke_dev_certificates.py <AuthKey.p8> <key id> <issuer id>
Standard library and the macOS tools only (security, openssl).
"""

import base64
import json
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request

API = 'https://api.appstoreconnect.apple.com'
DEVELOPMENT_TYPES = {'DEVELOPMENT', 'IOS_DEVELOPMENT'}


def b64url(data: bytes) -> bytes:
    return base64.urlsafe_b64encode(data).rstrip(b'=')


def der_to_raw(signature: bytes) -> bytes:
    """An ECDSA signature from DER (SEQUENCE of two INTEGERs) to r || s."""
    length = signature[1]
    i = 2 if length < 0x80 else 2 + (length & 0x7F)
    raw = b''
    for _ in range(2):
        if signature[i] != 0x02:
            raise ValueError('not a DER ECDSA signature')
        size = signature[i + 1]
        value = signature[i + 2:i + 2 + size]
        i += 2 + size
        raw += value.lstrip(b'\0').rjust(32, b'\0')
    return raw


def token(key_path: str, key_id: str, issuer: str) -> str:
    header = {'alg': 'ES256', 'kid': key_id, 'typ': 'JWT'}
    now = int(time.time())
    claims = {
        'iss': issuer,
        'iat': now,
        'exp': now + 600,
        'aud': 'appstoreconnect-v1',
    }
    signing_input = (
        b64url(json.dumps(header).encode())
        + b'.'
        + b64url(json.dumps(claims).encode())
    )
    der = subprocess.run(
        ['openssl', 'dgst', '-sha256', '-sign', key_path],
        input=signing_input,
        capture_output=True,
        check=True,
    ).stdout
    return (signing_input + b'.' + b64url(der_to_raw(der))).decode()


def normalized(serial: str) -> str:
    return serial.strip().upper().lstrip('0')


def keychain_serials() -> set[str]:
    """The serial numbers of the Apple Development certificates here."""
    pem = subprocess.run(
        ['security', 'find-certificate', '-a', '-c', 'Apple Development', '-p'],
        capture_output=True,
        text=True,
    ).stdout
    serials = set()
    for block in re.findall(
        r'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----', pem, re.S
    ):
        line = subprocess.run(
            ['openssl', 'x509', '-noout', '-serial'],
            input=block,
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        serials.add(normalized(line.split('=', 1)[1]))
    return serials


def call(method: str, path: str, bearer: str):
    request = urllib.request.Request(
        API + path, method=method, headers={'Authorization': 'Bearer ' + bearer}
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        body = response.read()
    return json.loads(body) if body else None


def main() -> int:
    key_path, key_id, issuer = sys.argv[1:4]
    serials = keychain_serials()
    if not serials:
        print('No Apple Development certificate in the keychain: nothing to revoke.')
        return 0
    bearer = token(key_path, key_id, issuer)
    query = urllib.parse.urlencode(
        {'limit': 200, 'fields[certificates]': 'serialNumber,certificateType,name'}
    )
    certificates = call('GET', '/v1/certificates?' + query, bearer)['data']
    revoked = 0
    for certificate in certificates:
        attributes = certificate['attributes']
        if attributes.get('certificateType') not in DEVELOPMENT_TYPES:
            continue
        if normalized(attributes.get('serialNumber', '')) not in serials:
            continue
        call('DELETE', '/v1/certificates/' + certificate['id'], bearer)
        print(f"Revoked {attributes.get('name')} ({attributes['serialNumber']}).")
        revoked += 1
    if revoked == 0:
        print('The keychain\'s development certificates are not on the team any more.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
