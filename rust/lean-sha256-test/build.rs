// SPDX-License-Identifier: MIT
//! Makes the vectors from the specification, so that they are never older than it, and passes the linker script to
//! the bare-metal form.

use std::env;
use std::error::Error;
use std::fs;
use std::path::PathBuf;
use std::process::Command;

fn main() -> Result<(), Box<dyn Error>> {
    let here = PathBuf::from(env::var("CARGO_MANIFEST_DIR")?);
    let root = here.join("../..").canonicalize()?;
    let out = PathBuf::from(env::var("OUT_DIR")?);
    let script = here.join("image.ld");
    for input in [
        &root.join("lean/LeanSha256"),
        &root.join("lean/Vectors.lean"),
        &script,
    ] {
        println!("cargo::rerun-if-changed={}", input.display());
    }
    // The core's build script waits for this lock too, because Lake must not run twice at once.
    let turn = fs::File::create(root.join(".lake/rust-build.lock"))?;
    turn.lock()?;
    for kind in ["functions", "hashes"] {
        let done = Command::new("lake")
            .args(["exe", "vectors", kind])
            .current_dir(&root)
            .output()?;
        if !done.status.success() {
            return Err(String::from_utf8_lossy(&done.stderr).into());
        }
        fs::write(out.join(kind), done.stdout)?;
    }
    turn.unlock()?;
    let calls = env::var("DEP_LEAN_SHA256_CALLS")?;
    println!("cargo::rustc-env=CALLS={calls}");
    if env::var("CARGO_CFG_TARGET_OS")? == "none" {
        println!("cargo::rustc-link-arg-bins=-T{}", script.display());
    }
    Ok(())
}
