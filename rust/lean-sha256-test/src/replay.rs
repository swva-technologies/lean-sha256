// SPDX-License-Identifier: MIT
//! Replays what the specification answers against the linked core.

use lean_sha256::Digest;

/// The core's functions, which its Rust face keeps to itself.
#[allow(unsafe_code)]
mod linked {
    include!(env!("CALLS"));
}

/// What this build's specification printed of each function.
const FUNCTIONS: &str = include_str!(concat!(env!("OUT_DIR"), "/functions"));
/// What it printed of whole messages.
const HASHES: &str = include_str!(concat!(env!("OUT_DIR"), "/hashes"));
/// Fewer lines than these mean that the generator lost some.
const FEWEST: (usize, usize) = (10_808, 257);

/// What came of a replay: how many answers agree, or the line that does not.
pub(crate) type Outcome = Result<usize, usize>;

/// Compares each function's answers.
pub(crate) fn functions() -> Outcome {
    each(FUNCTIONS, FEWEST.0, |line| {
        let mut words = [0; 8];
        let count = parse(line, &mut words)?;
        let expected = *words.get(count.checked_sub(1)?)?;
        let [function, a, b, c, d, e, f, _] = words;
        let answer = match function {
            0 => linked::lean_sha256_add(a, b),
            1 => linked::lean_sha256_round(a, b, c, d, e, f),
            2 => linked::lean_sha256_expand(a, b, c, d, e),
            3 => linked::lean_sha256_input(a, b, c),
            4 => linked::lean_sha256_blocks(a),
            5 => linked::lean_sha256_initial(a),
            6 => linked::lean_sha256_output(a, b, c),
            _ => return None,
        };
        Some(answer == expected)
    })
}

/// Compares whole hashes.
pub(crate) fn hashes(digest: impl Fn(&[u8]) -> Option<Digest>) -> Outcome {
    each(HASHES, FEWEST.1, |line| {
        let mut numbers = [0; 260];
        let count = parse(line, &mut numbers)?;
        let (expected, bytes) = numbers.get(..count)?.split_first_chunk::<4>()?;
        let mut message = [0; 256];
        for (to, from) in message.iter_mut().zip(bytes) {
            *to = u8::try_from(*from).ok()?;
        }
        Some(digest(message.get(..bytes.len())?) == Some(*expected))
    })
}

/// Checks every line. One that cannot be read counts as wrong.
fn each(vectors: &str, fewest: usize, check: impl Fn(&str) -> Option<bool>) -> Outcome {
    let mut count = 0_usize;
    for line in vectors.lines() {
        if check(line) != Some(true) {
            return Err(count);
        }
        count = count.saturating_add(1);
    }
    if count < fewest {
        Err(count)
    } else {
        Ok(count)
    }
}

/// Reads the numbers of a line, and says how many there are.
fn parse(line: &str, numbers: &mut [u64]) -> Option<usize> {
    let mut count = 0_usize;
    for column in line.split(' ') {
        *numbers.get_mut(count)? = column.parse().ok()?;
        count = count.checked_add(1)?;
    }
    Some(count)
}
