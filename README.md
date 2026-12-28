<!-- SPDX-License-Identifier: MIT -->
# Lean-sha256

SHA-256 (FIPS 180-4), specified and proved in Lean 4, compiled to C and linked into Rust without Lean's runtime.
[Odo](https://github.com/swva-technologies/odo), a virtual machine monitor for the seLe4n microkernel, checks the
files that it starts with it. [lean-boot](https://github.com/swva-technologies/lean-boot), the firmware of Odo's
guests, uses it for Secure Boot.

| Attribute | Value |
|-----------|-------|
| Version | `0.3.0` |
| Proved | the loop around the linked functions computes the hash of FIPS 180-4, for every message shorter than 2^61 bytes |
| Tested | the linked code against its specification and NIST's vectors; its cost, 30.9 instructions a byte, against a budget of 35 |
| Target | `aarch64-unknown-none-softfloat`, first on a Cortex-A76 |
| License | MIT |

It has no HMAC, no other hash and no file I/O. It does not use the processor's SHA-256 instructions.

## Where things are

| Path | Holds |
|---|---|
| [`Hash/Spec.lean`](lean/LeanSha256/Hash/Spec.lean) | **start here:** what SHA-256 is, and what is promised |
| [`Hash/Impl.lean`](lean/LeanSha256/Hash/Impl.lean) | the functions that run. Four give the next hash value from this one and a block, a word each. They reach no memory and allocate nothing |
| [`Hash/Refinement.lean`](lean/LeanSha256/Hash/Refinement.lean) | the proof, and `hash`, a model of the loop that the Rust crate runs |
| [`Hash/Theorems.lean`](lean/LeanSha256/Hash/Theorems.lean) | the constants are what the standard defines: parts of roots of primes |
| [`rust/lean-sha256`](rust/lean-sha256/src/lib.rs) | the Rust face: `digest` and `digest_of` |
| `rust/lean-sha256-test` | the test program |
| `lean/LeanSha256Audit`, `scripts` | the checks |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | what was decided, and what is left for later |

## Use it

Pin one commit, the same one for Cargo and for Lake. The build script of the crate runs Lake, which checks the
proof before the core is compiled, so a build needs Lean 4.37.1 on `PATH`.

```toml
# Cargo.toml
lean-sha256 = { git = "https://github.com/swva-technologies/lean-sha256", rev = "<commit>" }
```

```toml
# lakefile.toml
[[require]]
name = "LeanSha256"
git = "https://github.com/swva-technologies/lean-sha256"
rev = "<commit>"
```

`LeanSha256.Refinement.hash_kept` is the promise. A project with loops and memory of its own, as lean-boot has for
messages that come in pieces, can call `LeanSha256.Core.compress` from its own Lean code, where it is inlined.
It takes a hash value and a block as 32-bit words, and `LeanSha256.Refinement.compress_eq_spec` says that it is the
standard's.

## What is trusted

- Lean's kernel, its translation to C, and the C compiler in its toolchain.
- One function in C, `lean_sha256_compress`, which [the build script](rust/lean-sha256/build.rs) writes. It is one
  statement that calls the four functions of a block and gives their answers together, as `Refinement.next` does.
- The Rust loop of `digest_of`. It is written in the order of the proved model, which is short enough to compare
  by eye, and replayed on whole messages. No proof covers the Rust text itself.
- That the specification says what FIPS 180-4 says. NIST's vectors test that through the core.

## Check it

```sh
scripts/setup_lean.sh   # installs the pinned Lean toolchain
scripts/check.sh        # everything CI runs
```

It needs Git, Python 3.11 or later, `curl`, `zstd`, `shellcheck`, `rustup` and `qemu-system-aarch64`.
