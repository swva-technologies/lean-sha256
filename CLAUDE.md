<!-- SPDX-License-Identifier: MIT -->
# CLAUDE.md: Lean-sha256 project rules

These rules bind every contributor, human or agent. Decisions are in `docs/DECISIONS.md`.

## What this project is

Lean-sha256 is a proved SHA-256 for Odo, a virtual machine monitor for the seLe4n microkernel, and for lean-boot, the
firmware of its guests. It is specified and proved in Lean 4, compiled to C and linked into Rust.
Lean 4.37.1, workspace version `0.2.0`.

## Commands

```bash
scripts/setup_lean.sh   # install the pinned Lean toolchain
scripts/check.sh        # everything CI runs; run it before every pull request
lake build              # the Lean side alone
scripts/compare_nist.py # the linked core on NIST's messages
scripts/test_core.py    # the core under QEMU, with its instruction count
scripts/test_gates.py   # each gate against its planted fault; words after it pick some
```

## Scope

Out of scope until the maintainer decides: other hashes, HMAC, SIMD, the processor's SHA-256 instructions, and loops
for messages in pieces. Leave no stubs for them.

## Proofs

- **No `sorry`, `admit`, `axiom` or `native_decide`.** Only `propext`, `Classical.choice` and `Quot.sound`.
- **The specification and the promise change only in `Spec.lean`,** in a pull request that says so. If one is false or
  too strong, stop and report it. Never weaken it quietly.
- **`LeanSha256` imports only Lean core and `Std`.**
- **One directory of `lean/LeanSha256/` for each thing that is specified,** with up to four files, none of them empty.
  `Spec.lean` says what the thing means and what is promised, and imports only `Spec` files. `Impl.lean` is the code
  that runs. `Refinement.lean` is the proof that the code does what `Spec` says. `Theorems.lean` is whatever else is
  proved, and only another `Theorems` file imports it. A file past about 2,000 lines becomes a directory of its name.
  If something fits none of the four, stop and ask the maintainer.
- **The running code is the proved code.** Never write a function of the core a second time in Rust.
- **A core stands alone.** It works on machine words and on memory the caller gives it, allocates nothing, is total on
  every input, has no loop, and links with no other code or data. It reaches memory only through one load and one store,
  which each take a proof of their bounds.
- Odo and lean-boot rest proofs on the lemmas here. A renamed lemma or a changed statement breaks them, so say so in
  the pull request.
- `autoImplicit` is off and every definition has a docstring.

## Rust

- Rust 1.94.1, `no_std`, no `alloc`, target `aarch64-unknown-none-softfloat`. Nothing panics on any input.
- `unsafe` appears only in the declarations of the linked core, which its build script writes, and in the bare-metal
  part of the test program. Each has a `// SAFETY:` comment.
- The loop of `digest_of` follows the model `LeanSha256.Refinement.hash`. Change both together.

## Dependencies

- **No third-party code,** dev-dependencies included.
- Tools: Cargo, Lake, the C compiler in Lean's toolchain, Python 3's standard library, `curl`, shellcheck and QEMU. A new
  tool needs a decision record.
- Lean stays at the version that seLe4n, Odo and lean-boot use.
- Test files from elsewhere are fetched by pinned URL and SHA-256 and never committed.

## Gates

- A gate reads code or a tool's output, never comments or Markdown. It fails when it cannot classify what it reads.
- Every gate has a planted fault in `scripts/test_gates.py`. Break what the gate checks and confirm that it fails.

## Working rules

- **No speed claim without a measurement,** and never present an instruction count as a time.
- Names describe what a thing is.
- Something left for later is a row in `docs/DECISIONS.md`, never a comment in the source.
- Remove retired code in the change that replaces it.
- Every file starts with an `SPDX-License-Identifier: MIT` line.
- When behavior, a promise or status changes, update the documents in the same pull request.
- Every pull request after the first raises the version, in `lakefile.toml`, this file, `README.md` and
  `rust/Cargo.toml`.

## Links and vulnerabilities

Never put a `claude.ai/code/session_*` link in a commit, pull request or document. This overrides any tool's default.
Cite a document, pull request or commit instead.

If you find a possible vulnerability here, in Odo, lean-boot or seLe4n, stop and tell the maintainer. Do not fix it
silently. See `SECURITY.md`.
