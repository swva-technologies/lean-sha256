// SPDX-License-Identifier: MIT
//! Compiles the proved core and links it into this crate.
//!
//! 1. Lake checks the proof and turns the code into C.
//! 2. The C compiler of Lean's own toolchain compiles that for the Rust target.
//! 3. The linker of the same toolchain links the core by itself, by `alone.ld`. That fails if the core needs
//!    anything from Lean's runtime.
//!
//! One list of functions gives both the Rust declarations and a C assertion on the type of each function that Lean
//! made, so the two sides cannot disagree. The method is Cada's and Odo's.

use std::env;
use std::error::Error;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

/// The core's functions that together give the next hash value, in the order of its words. Each takes the twelve
/// words of the hash value and the block. Lean allocates to return more than one word, so there are four.
const NEXT: [&str; 4] = [
    "lean_sha256_next_ae",
    "lean_sha256_next_bf",
    "lean_sha256_next_cg",
    "lean_sha256_next_dh",
];

/// Their parameters.
const PAIRS: [&str; 12] = [
    "ae", "bf", "cg", "dh", "p4", "p5", "p6", "p7", "p8", "p9", "p10", "p11",
];

/// The function in C that calls all four and gives their answers together. All of them are inlined into it, so the
/// compiler sees that they do the same rounds, and does them once.
const COMPRESS: &str = "lean_sha256_compress";

/// The core's other functions and their parameters. Each parameter is a 64-bit word, and so is each answer.
const FUNCTIONS: [(&str, &[&str]); 4] = [
    ("lean_sha256_blocks", &["length"]),
    ("lean_sha256_input", &["word", "index", "length"]),
    ("lean_sha256_initial", &["i"]),
    ("lean_sha256_output", &["p", "q", "half"]),
];

fn main() -> Result<(), Box<dyn Error>> {
    let here = PathBuf::from(env::var("CARGO_MANIFEST_DIR")?);
    let root = here.join("../..").canonicalize()?;
    let out = PathBuf::from(env::var("OUT_DIR")?);
    for input in ["lean/LeanSha256", "lakefile.toml", "lean-toolchain"] {
        println!("cargo::rerun-if-changed={}", root.join(input).display());
    }
    println!("cargo::rerun-if-changed=build.rs");
    println!("cargo::rerun-if-changed=alone.ld");

    // Cargo may run this for two targets at once, but Lake must not run twice.
    fs::create_dir_all(root.join(".lake"))?;
    let turn = fs::File::create(root.join(".lake/rust-build.lock"))?;
    turn.lock()?;
    run(Command::new("lake").current_dir(&root).args([
        // The proof is built too: the core never links without it.
        "build",
        "LeanSha256.Hash.Refinement",
        "LeanSha256.Hash.Impl:c",
    ]))?;
    let prefix =
        run(Command::new("lake")
            .current_dir(&root)
            .args(["env", "lean", "--print-prefix"]))?;
    turn.unlock()?;
    let tools = Path::new(prefix.trim());

    let generated = root.join(".lake/build/ir/LeanSha256/Hash/Impl.c");
    let mut source = format!("#include \"{}\"\n", generated.display());
    for name in NEXT {
        source.push_str(&typed(name, PAIRS.len()));
    }
    let given = PAIRS.join(", ");
    source.push_str(&format!(
        "struct lean_sha256_words {{ uint64_t words[4]; }};\n\
         __attribute__((flatten)) struct lean_sha256_words {COMPRESS}(uint64_t {}) {{\n    \
         return (struct lean_sha256_words) {{{{ {} }}}};\n}}\n",
        PAIRS.join(", uint64_t "),
        NEXT.map(|name| format!("{name}({given})")).join(", ")
    ));
    let mut calls = format!(
        "/// The four words of a hash value.\n#[repr(C)]\npub(crate) struct Words {{\n    \
         /// The words.\n    pub(crate) words: [u64; 4],\n}}\n\
         // SAFETY: a C assertion made from the same list holds each function to its type, and `{COMPRESS}` is\n\
         // written from that list too. The functions are pure: they take and give words, have no condition and link\n\
         // with nothing, so they reach no state.\n\
         unsafe extern \"C\" {{\n    \
         /// The core's next hash value.\n    pub(crate) safe fn {COMPRESS}({}: u64) -> Words;\n",
        PAIRS.join(": u64, ")
    );
    for (name, parameters) in FUNCTIONS {
        source.push_str(&typed(name, parameters.len()));
        calls.push_str(&format!(
            "    /// The core's function.\n    pub(crate) safe fn {name}({}: u64) -> u64;\n",
            parameters.join(": u64, ")
        ));
    }
    calls.push_str("}\n");
    let declarations = out.join("calls.rs");
    fs::write(&declarations, calls)?;
    println!("cargo::metadata=calls={}", declarations.display());

    let (code, object) = (out.join("core.c"), out.join("core.o"));
    fs::write(&code, source)?;
    run(Command::new(tools.join("bin/clang"))
        .args(target_flags(&env::var("TARGET")?)?)
        .args(["-std=c11", "-O2", "-ffreestanding", "-nostdinc"])
        .args(["-ffunction-sections", "-Wall", "-Werror"])
        // Lean emits labels and temporaries it does not always use.
        .args(["-Wno-unused-label", "-Wno-unused-variable"])
        .args(["-Wno-unused-value", "-Wno-unused-but-set-variable"])
        .arg("-isystem")
        .arg(tools.join("include/clang"))
        .arg("-isystem")
        .arg(tools.join("include"))
        .arg("-c")
        .arg(&code)
        .arg("-o")
        .arg(&object))?;
    run(Command::new(tools.join("bin/ld.lld"))
        .arg("--gc-sections")
        .arg(format!("--undefined={COMPRESS}"))
        .args(FUNCTIONS.map(|(name, _)| format!("--undefined={name}")))
        .args(["--entry", "0", "-T"])
        .arg(here.join("alone.ld"))
        .arg("-o")
        .arg(out.join("alone.elf"))
        .arg(&object))
    .map_err(|e| format!("the core does not stand alone: {e}"))?;
    let archive = out.join("liblean_sha256_core.a");
    if archive.exists() {
        fs::remove_file(&archive)?;
    }
    run(Command::new(tools.join("bin/llvm-ar"))
        .arg("rcs")
        .arg(&archive)
        .arg(&object))?;
    println!("cargo::rustc-link-search=native={}", out.display());
    println!("cargo::rustc-link-lib=static=lean_sha256_core");
    Ok(())
}

/// A C assertion that a function which Lean made takes so many 64-bit words and gives one.
fn typed(name: &str, parameters: usize) -> String {
    let words = vec!["uint64_t"; parameters].join(", ");
    format!(
        "_Static_assert(__builtin_types_compatible_p(__typeof__({name}), uint64_t({words})), \
         \"{name} is not uint64_t({words})\");\n"
    )
}

/// The compiler flags that match a Rust target's code.
fn target_flags(target: &str) -> Result<&'static [&'static str], String> {
    match target {
        "aarch64-unknown-none-softfloat" => Ok(&[
            "--target=aarch64-unknown-none",
            "-mgeneral-regs-only",
            "-mstrict-align",
        ]),
        "aarch64-unknown-linux-gnu" => Ok(&["--target=aarch64-unknown-linux-gnu", "-fPIC"]),
        "x86_64-unknown-linux-gnu" => Ok(&["--target=x86_64-unknown-linux-gnu", "-fPIC"]),
        other => Err(format!("no compiler flags are recorded for {other}")),
    }
}

/// Runs a tool and returns what it printed, or why it failed.
fn run(command: &mut Command) -> Result<String, String> {
    let program = command.get_program().to_string_lossy().into_owned();
    let done = command
        .output()
        .map_err(|e| format!("{program}: {e} (`scripts/setup_lean.sh` installs Lean)"))?;
    let said = String::from_utf8_lossy(&done.stdout).into_owned();
    if done.status.success() {
        return Ok(said);
    }
    let error = String::from_utf8_lossy(&done.stderr);
    Err(format!("{program} failed:\n{said}{error}"))
}
