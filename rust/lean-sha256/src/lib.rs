// SPDX-License-Identifier: MIT
//! SHA-256, with a core that is proved in Lean.
//!
//! `LeanSha256.Spec` states the hash function of FIPS 180-4. The core computes the padding and works
//! on a whole block in one call. This crate runs the loop of `LeanSha256.Refinement.hash` over the blocks. By
//! `hash_kept`, that loop computes the hash of every message shorter than 2^61 bytes.
//!
//! The message is read once, in order, and nothing is copied, so a file can be hashed where it lies.

#![no_std]

/// The linked core, declared by `build.rs`.
#[allow(unsafe_code)]
mod linked {
    include!(concat!(env!("OUT_DIR"), "/calls.rs"));
}

/// A hash: word `i` is bytes `8 i` to `8 i + 7`, the first in the lowest place.
pub type Digest = [u64; 4];

/// Messages of this many bytes and more have no hash.
const LIMIT: u64 = 1 << 61;

/// The hash of `message`, or `None` if it has 2^61 bytes or more.
#[must_use]
pub fn digest(message: &[u8]) -> Option<Digest> {
    digest_of(u64::try_from(message.len()).ok()?, |i| {
        let rest = usize::try_from(i)
            .ok()
            .and_then(|i| message.get(i.checked_mul(8)?..))
            .unwrap_or_default();
        let bytes = rest.first_chunk().copied().unwrap_or_else(|| {
            let mut last = [0; 8];
            last.iter_mut().zip(rest).for_each(|(to, from)| *to = *from);
            last
        });
        u64::from_be_bytes(bytes)
    })
}

/// The hash of a message of `length` bytes, or `None` if that is 2^61 or more.
///
/// `load(i)` is the message's bytes `8 i` to `8 i + 7`, the first in the highest
/// place. It is called once for each `i` with `8 i < length`, in order. In the
/// last word, bytes past the message's end may be anything.
#[must_use]
pub fn digest_of(length: u64, mut load: impl FnMut(u64) -> u64) -> Option<Digest> {
    if length >= LIMIT {
        return None;
    }
    let present = length.div_ceil(8);
    // The hash value in the first four words, and then a block.
    let [ae, bf, cg, dh] = [0, 1, 2, 3].map(|i| linked::lean_sha256_initial(i));
    let mut words = [ae, bf, cg, dh, 0, 0, 0, 0, 0, 0, 0, 0];
    for block in 0..linked::lean_sha256_blocks(length) {
        for (word, j) in words.iter_mut().skip(4).zip(0..) {
            // The length is below 2^61, so this is exact.
            let i = block.wrapping_mul(8).wrapping_add(j);
            let loaded = if i < present { load(i) } else { 0 };
            *word = linked::lean_sha256_input(loaded, i, length);
        }
        // Its answer is the address of `words`.
        let _ = linked::lean_sha256_compress(&mut words);
    }
    let [ae, bf, cg, dh, ..] = words;
    Some([
        linked::lean_sha256_output(ae, bf, 0),
        linked::lean_sha256_output(cg, dh, 0),
        linked::lean_sha256_output(ae, bf, 1),
        linked::lean_sha256_output(cg, dh, 1),
    ])
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A digest's words in the order the standard prints them.
    fn printed(digest: Digest) -> [u64; 4] {
        digest.map(u64::swap_bytes)
    }

    #[test]
    fn a_million_letters_hash_to_the_published_value() {
        // NIST's third example for SHA-256: a message longer than the
        // specification's vectors.
        let letters = digest_of(1_000_000, |_| u64::from_be_bytes([b'a'; 8]));
        assert_eq!(
            letters.map(printed),
            Some([
                0xcdc7_6e5c_9914_fb92,
                0x81a1_c7e2_84d7_3e67,
                0xf180_9a48_a497_200e,
                0x046d_39cc_c711_2cd0
            ])
        );
    }

    #[test]
    fn the_message_is_read_once_in_order_and_no_further() {
        for length in 0..200 {
            let mut next = 0;
            let _ = digest_of(length, |i| {
                assert_eq!(i, next);
                next += 1;
                0
            });
            assert_eq!(next, length.div_ceil(8));
        }
    }

    #[test]
    fn a_message_too_long_for_the_standard_has_no_hash() {
        assert_eq!(digest_of(LIMIT, |_| 0), None);
        assert_eq!(digest_of(u64::MAX, |_| 0), None);
    }
}
