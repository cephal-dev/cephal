//! The encryption of the sync (Noise, `docs/SYNC_DESIGN.md` §7.2) and of the
//! vault (`docs/VAULT_DESIGN.md` §4), for `lib/native/crypto.dart`: calls to
//! the RustCrypto libraries through a C interface, and nothing more.
//!
//! Every function takes pointers from Dart, which checked the lengths. A
//! panic ends the app rather than go through Dart (`panic = "abort"`).

use aes_gcm::Aes256Gcm;
use argon2::{Algorithm, Argon2, Params, Version};
use chacha20poly1305::ChaCha20Poly1305;
use chacha20poly1305::aead::{AeadInOut, KeyInit};
use sha2::{Digest, Sha256};
use std::slice;
use zeroize::Zeroize;

const OK: i32 = 0;
/// Changed, or made with another key: nothing was decrypted.
const NOT_AUTHENTIC: i32 = 1;
const REFUSED: i32 = 2;

const KEY: usize = 32;
const HASH: usize = 32;
const NONCE: usize = 12;
const TAG: usize = 16;

/// A pointer to nothing is allowed for an empty text.
unsafe fn bytes<'a>(at: *const u8, length: usize) -> &'a [u8] {
    if length == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(at, length) }
    }
}

unsafe fn bytes_mut<'a>(at: *mut u8, length: usize) -> &'a mut [u8] {
    if length == 0 {
        &mut []
    } else {
        unsafe { slice::from_raw_parts_mut(at, length) }
    }
}

fn seal<C: AeadInOut + KeyInit>(
    key: &[u8],
    nonce: &[u8],
    aad: &[u8],
    data: &mut [u8],
    tag: &mut [u8],
) -> i32 {
    let (Ok(cipher), Ok(nonce)) = (C::new_from_slice(key), nonce.try_into()) else {
        return REFUSED;
    };
    match cipher.encrypt_inout_detached(nonce, aad, data.into()) {
        Ok(made) => {
            tag.copy_from_slice(&made);
            OK
        }
        Err(_) => REFUSED,
    }
}

fn open<C: AeadInOut + KeyInit>(
    key: &[u8],
    nonce: &[u8],
    aad: &[u8],
    data: &mut [u8],
    tag: &[u8],
) -> i32 {
    let (Ok(cipher), Ok(nonce), Ok(tag)) =
        (C::new_from_slice(key), nonce.try_into(), tag.try_into())
    else {
        return REFUSED;
    };
    match cipher.decrypt_inout_detached(nonce, aad, data.into(), tag) {
        Ok(()) => OK,
        Err(_) => NOT_AUTHENTIC,
    }
}

/// Encrypts `data` in place and writes its tag: ChaCha20-Poly1305, or
/// AES-256-GCM when `aes` is not 0.
///
/// # Safety
/// `key`, `nonce` and `tag` point to 32, 12 and 16 bytes, `aad` and `data` to
/// their lengths; `data` and `tag` do not overlap the others.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_seal(
    aes: i32,
    key: *const u8,
    nonce: *const u8,
    aad: *const u8,
    aad_length: usize,
    data: *mut u8,
    length: usize,
    tag: *mut u8,
) -> i32 {
    let (key, nonce, aad, data, tag) = unsafe {
        (
            bytes(key, KEY),
            bytes(nonce, NONCE),
            bytes(aad, aad_length),
            bytes_mut(data, length),
            bytes_mut(tag, TAG),
        )
    };
    if aes != 0 {
        seal::<Aes256Gcm>(key, nonce, aad, data, tag)
    } else {
        seal::<ChaCha20Poly1305>(key, nonce, aad, data, tag)
    }
}

/// Decrypts `data` in place, once its tag is checked; otherwise returns 1 and
/// leaves it as it was.
///
/// # Safety
/// As [`cephal_seal`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_open(
    aes: i32,
    key: *const u8,
    nonce: *const u8,
    aad: *const u8,
    aad_length: usize,
    data: *mut u8,
    length: usize,
    tag: *const u8,
) -> i32 {
    let (key, nonce, aad, data, tag) = unsafe {
        (
            bytes(key, KEY),
            bytes(nonce, NONCE),
            bytes(aad, aad_length),
            bytes_mut(data, length),
            bytes(tag, TAG),
        )
    };
    if aes != 0 {
        open::<Aes256Gcm>(key, nonce, aad, data, tag)
    } else {
        open::<ChaCha20Poly1305>(key, nonce, aad, data, tag)
    }
}

/// Argon2id (RFC 9106) of `password`, erased afterwards, in `memory` KiB.
///
/// # Safety
/// Each pointer points to its length; `password` and `out` can be written.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_argon2id(
    password: *mut u8,
    password_length: usize,
    salt: *const u8,
    salt_length: usize,
    memory: u32,
    iterations: u32,
    parallelism: u32,
    out: *mut u8,
    out_length: usize,
) -> i32 {
    let (password, salt, out) = unsafe {
        (
            bytes_mut(password, password_length),
            bytes(salt, salt_length),
            bytes_mut(out, out_length),
        )
    };
    let made = Params::new(memory, iterations, parallelism, Some(out_length)).and_then(|params| {
        Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
            .hash_password_into(password, salt, out)
    });
    password.zeroize();
    if made.is_ok() { OK } else { REFUSED }
}

/// A SHA-256 to be given a file bit by bit; ended by [`cephal_sha256_end`].
#[unsafe(no_mangle)]
pub extern "C" fn cephal_sha256_start() -> *mut Sha256 {
    Box::into_raw(Box::new(Sha256::new()))
}

/// # Safety
/// `state` comes from [`cephal_sha256_start`] and was not ended; `data` points
/// to `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_sha256_add(state: *mut Sha256, data: *const u8, length: usize) {
    let (state, data) = unsafe { (&mut *state, bytes(data, length)) };
    state.update(data);
}

/// Writes the 32 bytes of the hash to `out`, and frees `state`.
///
/// # Safety
/// `state` comes from [`cephal_sha256_start`] and is not used again; `out`
/// points to 32 bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_sha256_end(state: *mut Sha256, out: *mut u8) {
    let state = unsafe { Box::from_raw(state) };
    unsafe { bytes_mut(out, HASH) }.copy_from_slice(&state.finalize());
}

/// Frees `state` alone, for a hash given up.
///
/// # Safety
/// As [`cephal_sha256_end`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn cephal_sha256_drop(state: *mut Sha256) {
    drop(unsafe { Box::from_raw(state) });
}

/// The published vectors, through the interface Dart calls: run on ARM by CI,
/// where the processor's own instructions are others than on a computer.
#[cfg(test)]
mod tests {
    use super::*;

    fn hex(text: &str) -> Vec<u8> {
        let digits: Vec<u32> = text.chars().filter_map(|c| c.to_digit(16)).collect();
        digits.chunks(2).map(|d| (d[0] * 16 + d[1]) as u8).collect()
    }

    fn check(aes: i32, key: &[u8], nonce: &[u8], aad: &[u8], plain: &[u8], sealed: &[u8]) {
        let mut data = plain.to_vec();
        let mut tag = [0; TAG];
        let (k, n, a, l) = (key.as_ptr(), nonce.as_ptr(), aad.as_ptr(), aad.len());
        unsafe {
            let done = cephal_seal(aes, k, n, a, l, data.as_mut_ptr(), data.len(), tag.as_mut_ptr());
            assert_eq!(done, OK);
            assert_eq!([&data[..], &tag[..]].concat(), sealed);
            tag[3] ^= 1;
            let done = cephal_open(aes, k, n, a, l, data.as_mut_ptr(), data.len(), tag.as_ptr());
            assert_eq!(done, NOT_AUTHENTIC);
            assert_eq!(data, sealed[..plain.len()], "left as it was");
            tag[3] ^= 1;
            let done = cephal_open(aes, k, n, a, l, data.as_mut_ptr(), data.len(), tag.as_ptr());
            assert_eq!(done, OK);
        }
        assert_eq!(data, plain);
    }

    #[test]
    fn chacha20_poly1305_of_rfc_8439() {
        let key: Vec<u8> = (0x80..0xa0).collect();
        check(
            0,
            &key,
            &hex("070000004041424344454647"),
            &hex("50515253c0c1c2c3c4c5c6c7"),
            b"Ladies and Gentlemen of the class of '99: If I could offer you \
              only one tip for the future, sunscreen would be it.",
            &hex(
                "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6
                 3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36
                 92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc
                 3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691",
            ),
        );
    }

    #[test]
    fn aes_256_gcm_of_its_designers() {
        check(
            1,
            &hex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308"),
            &hex("cafebabefacedbaddecaf888"),
            &hex("feedfacedeadbeeffeedfacedeadbeefabaddad2"),
            &hex(
                "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72
                 1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39",
            ),
            &hex(
                "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa
                 8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662
                 76fc6ece0f4e1768cddf8853bb2d551b",
            ),
        );
        check(
            1,
            &[0; KEY],
            &[0; NONCE],
            &[],
            &[],
            &hex("530f8afbc74536b9a963b4f1c4cb738b"),
        );
    }

    #[test]
    fn sha_256_in_parts() {
        let part = [b'a'; 999];
        let mut out = [0; HASH];
        unsafe {
            let state = cephal_sha256_start();
            for _ in 0..1001 {
                cephal_sha256_add(state, part.as_ptr(), part.len());
            }
            cephal_sha256_add(state, part.as_ptr(), 1);
            cephal_sha256_end(state, out.as_mut_ptr());
            cephal_sha256_drop(cephal_sha256_start());
        }
        // One million times the letter a.
        assert_eq!(
            out[..],
            hex("cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"),
        );
    }

    /// From the reference implementation (`test/vault/vectors.json`).
    #[test]
    fn argon2id_of_the_reference() {
        let mut password = *b"correct horse battery staple";
        let salt = hex("dd213d550f762c807627fa3102a0828f");
        let mut out = [0; KEY];
        let done = unsafe {
            cephal_argon2id(
                password.as_mut_ptr(),
                password.len(),
                salt.as_ptr(),
                salt.len(),
                19456,
                2,
                1,
                out.as_mut_ptr(),
                out.len(),
            )
        };
        assert_eq!(done, OK);
        assert_eq!(out[..], hex("25d865ad340d32ba14b40132b9b1805ab0fcb3de9b1adaaeac1207c297dde4f7"));
        assert!(password.iter().all(|b| *b == 0), "erased");
    }
}
