-- SPDX-License-Identifier: MIT
import Lean

/-!
# What each file of a unit is for

A unit is a directory of `lean/LeanSha256/`, for one thing that is specified. It has up to four files:

* `Spec`: what the thing means and what is promised of it.
* `Impl`: the code that runs.
* `Refinement`: the proof that the code does what the specification says.
* `Theorems`: whatever else is proved of the thing. Nothing else rests on it.

A `Refinement` can be a directory. Then the file of that name only imports its parts.
The audits ask here for the role of a module.
-/

namespace LeanSha256Audit

open Lean

/-- What a module holds. -/
inductive Role where
  /-- What a thing means, and what is promised of it. -/
  | spec
  /-- Code that runs. -/
  | impl
  /-- That the code does what the specification says. -/
  | refinement
  /-- Everything else that is proved. -/
  | theorems
  deriving BEq

/-- The role of a module of `LeanSha256`, or `none` if it is outside the layout. -/
def roleOf? (module : Name) : Option Role :=
  match module.components with
    | [`LeanSha256, _, `Spec] => some .spec
    | [`LeanSha256, _, `Impl] => some .impl
    | [`LeanSha256, _, `Refinement] | [`LeanSha256, _, `Refinement, _] => some .refinement
    | [`LeanSha256, _, `Theorems] => some .theorems
    | _ => none

/-- The role of the module that a declaration comes from. -/
def roleOfDecl? (env : Environment) (decl : Name) : Option Role := do
  roleOf? env.header.moduleNames[← env.getModuleIdxFor? decl]!

end LeanSha256Audit
