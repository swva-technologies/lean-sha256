-- SPDX-License-Identifier: MIT
import LeanSha256

/-!
# The promise that is kept

One theorem for each list of promises in the specification, about the core that runs. The audit in
`LeanSha256Audit.Audit` counts them, and names those that are still open.
-/

namespace LeanSha256Audit

open LeanSha256

/-- The core's functions, in the loops that the Rust face runs, compute the standard's hash. -/
theorem sha256_core : Spec.Promise Refinement.hash := Refinement.hash_kept

end LeanSha256Audit
