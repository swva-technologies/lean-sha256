// SPDX-License-Identifier: MIT
//! Test program for the linked core. It is never part of a product.
//!
//! It replays what the specification answers against the linked core, on the host and as a bare-metal program on an
//! emulated Cortex-A76. There it also counts instructions. On the host it can compare a file of messages and hashes
//! from elsewhere, one pair a line in hexadecimal.

#![cfg_attr(target_os = "none", no_std, no_main)]

#[cfg(target_os = "none")]
mod bare_metal;
mod replay;

use core::fmt::Write;

/// Replays everything, says what came of it, and gives whether all of it was right.
fn replay_all(out: &mut impl Write) -> bool {
    let mut good = true;
    for (name, outcome) in [
        ("functions", replay::functions()),
        ("whole hashes", replay::hashes(lean_sha256::digest)),
    ] {
        good &= match outcome {
            Ok(count) => writeln!(out, "{name}: {count} answers agree").is_ok(),
            Err(line) => {
                let _ = writeln!(out, "{name}: after {line} answers, one differs");
                false
            }
        };
    }
    good
}

#[cfg(not(target_os = "none"))]
fn main() -> std::process::ExitCode {
    struct Terminal;
    impl Write for Terminal {
        fn write_str(&mut self, text: &str) -> core::fmt::Result {
            print!("{text}");
            Ok(())
        }
    }
    let mut good = replay_all(&mut Terminal);
    for name in std::env::args().skip(1) {
        let outcome = std::fs::read_to_string(&name)
            .map_err(|e| e.to_string())
            .and_then(|pairs| compare(&pairs));
        match outcome {
            Ok(count) => println!("from elsewhere: {count} hashes agree"),
            Err(why) => {
                println!("{name}: {why}");
                good = false;
            }
        }
    }
    std::process::ExitCode::from(u8::from(!good))
}

/// Compares the hashes of a file with the core's.
#[cfg(not(target_os = "none"))]
fn compare(pairs: &str) -> Result<usize, String> {
    let bytes = |text: &str| -> Option<Vec<u8>> {
        let (pairs, []) = text.as_bytes().as_chunks::<2>() else {
            return None;
        };
        let byte = |pair| u8::from_str_radix(core::str::from_utf8(pair).ok()?, 16).ok();
        pairs.iter().map(|pair| byte(pair)).collect()
    };
    let mut count = 0_usize;
    for line in pairs.lines() {
        let unread = || format!("line {count} cannot be read");
        let (message, hash) = line.split_once(' ').ok_or_else(unread)?;
        let (message, hash) = bytes(message).zip(bytes(hash)).ok_or_else(unread)?;
        let found = lean_sha256::digest(&message).map(|d| d.map(u64::to_le_bytes).concat());
        if found != Some(hash) {
            return Err(format!("after {count} hashes, one differs"));
        }
        count = count.saturating_add(1);
    }
    Ok(count)
}
