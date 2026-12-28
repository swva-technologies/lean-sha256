<!-- SPDX-License-Identifier: MIT -->
# Decisions

"Maintainer" marks what the maintainer decided. "Default" marks a technical choice that they can change by saying so.
Numbers are never reused.

| ID | Decision | By |
|----|----------|----|
| D1 | SHA-256 has a repository of its own, which Odo and lean-boot pin. Before, each had a copy of the same specification, functions and proof | Maintainer, 28 December 2026 |
| D2 | The code and proof are Odo's, at its commit `a971915`, under MIT. Names and comments changed, and the promise is stated in `Spec` | Default |
| D3 | It holds the seven functions on pairs of words, their proofs, and the Rust loops for a message that can be read as a whole. lean-boot's loops for a message in pieces stay there, because they rest on its own model of memory | Default |
| D4 | The functions are marked both `@[export]` and `@[inline]`, so another project's Lean code can use them at no cost | Default, tested |
| D5 | The layout, the audits, the gates and the build of a core are taken from Lean-gz, which has the same owner and license | Default |
| D6 | At most 80 instructions for each byte, which was Odo's budget. D7 lowers it | Default |
| D7 | One call works on a whole block. Before, Rust called Lean for each round, with the words packed in pairs: 68.4 instructions a byte, and now 31.1, counted by `scripts/test_core.py`. Lean allocates to return more than one word, so the call works in twelve words of the caller's memory. That adds a load and a store to what is trusted, and takes the loop over the rounds in Rust away from it. The budget is 35. D8 replaces the memory | Maintainer asked for it, 28 December 2026. The form is a default |
| D8 | No memory in the core, so its load and store need no trust. Four pure functions each give one word of the next hash value, and one function in C calls all four and gives the words together. The compiler inlines them there and does their common rounds once, so the cost is 30.9 instructions a byte. The function in C is trusted in place of the load and store. The budget fails if the compiler stops merging the rounds | Maintainer, 28 December 2026 |

## Left for later

| What | Where |
|---|---|
| Prove this specification equal to the one of VCVio, which Assay uses | in `swva-technologies/assay-bridge`, so that nothing here depends on it |
| Use the processor's SHA-256 instructions | only if a measurement shows the need. They would be trusted |
