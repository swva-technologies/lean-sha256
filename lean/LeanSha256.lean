-- SPDX-License-Identifier: MIT
import LeanSha256.Hash.Impl
import LeanSha256.Hash.Refinement
import LeanSha256.Hash.Spec
import LeanSha256.Hash.Theorems

/-!
# Lean-sha256

One unit, `Hash`, in four files: `Spec` says what SHA-256 is and what the core promises, `Impl` is the code
that runs, `Refinement` proves that it keeps the promise, and `Theorems` has the rest.
-/
