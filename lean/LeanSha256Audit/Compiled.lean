-- SPDX-License-Identifier: MIT
import Lean
import LeanSha256
import LeanSha256Audit.Roles

/-!
# Audit of what the core compiles to

Elaborating this file fails unless every function that an exported one can reach is compiled to arithmetic on
machine words, loads and stores of the memory that the caller gave, and calls to other such functions. It reads the form that Lean's compiler turns into C, which names
every allocation, closure, boxed value and change of a reference count. None is allowed, and anything that this
file does not recognise is refused:

* **No constant.** Lean computes one in a module initialiser. That never runs in a linked core, which would
  read 0.
* **No recursion.** The loop is around the core, so the work of each of its functions is bounded.
* **One owner of memory.** Lean shares a value by raising its reference count. So a function that used memory's old
  contents after a store in place is refused with the other changes of a count.

It also fails if anything outside an `Impl` file is exported, so what runs is where a reader looks for it. The
specification has code too, because tests run it.
-/

namespace LeanSha256Audit

open Lean Elab Command IR

/-- Why an expression may not be in a core, if it may not. -/
def refusedExpr? (allowed : Name → Bool) : IR.Expr → Option String
  | .fap f _ => if allowed f then none else some s!"calls {f}"
  | .lit (.num _) => none
  | .lit (.str _) => some "holds a string"
  | .ctor .. | .reuse .. => some "builds an object"
  | .reset .. | .isShared _ => some "asks for a reference count"
  | .proj .. | .uproj .. | .sproj .. => some "reads a field of an object"
  | .pap .. => some "builds a closure"
  | .ap .. => some "calls a closure"
  | .box .. | .unbox _ => some "boxes a value"

/-- Everything a function's body may not contain but does. -/
partial def refusedIn (allowed : Name → Bool) : FnBody → List String
  | .vdecl _ _ e b => (refusedExpr? allowed e).toList ++ refusedIn allowed b
  | .jdecl _ _ v b => refusedIn allowed v ++ refusedIn allowed b
  | .case _ _ _ alts => alts.toList.flatMap fun
    | .ctor _ b | .default b => refusedIn allowed b
  | .ret _ | .jmp .. | .unreachable => []
  | .inc .. | .dec .. | .del .. => ["changes a reference count"]
  | .set .. | .setTag .. | .uset .. | .sset .. => ["writes to an object"]

/-- The functions a body calls. -/
partial def callsIn : FnBody → List Name
  | .vdecl _ _ (.fap f _) b => f :: callsIn b
  | .vdecl _ _ _ b => callsIn b
  | .jdecl _ _ v b => callsIn v ++ callsIn b
  | .case _ _ _ alts => alts.toList.flatMap fun
    | .ctor _ b | .default b => callsIn b
  | _ => []

/-- The operations on machine words that the core may use. Conversions to and from unbounded numbers are left out,
because a large one is an object. -/
def wordOperations : List Name :=
  [``UInt64.add, ``UInt64.sub, ``UInt64.land, ``UInt64.lor, ``UInt64.xor, ``UInt64.shiftLeft,
   ``UInt64.shiftRight, ``UInt64.decEq, ``UInt64.decLt, ``UInt64.decLe, ``UInt64.toUInt32,
   ``UInt32.add, ``UInt32.sub, ``UInt32.land, ``UInt32.lor, ``UInt32.xor, ``UInt32.shiftLeft,
   ``UInt32.shiftRight, ``UInt32.toUInt64]

/-- The loads and stores of the memory that the caller gives. Each takes a proof of its bounds. -/
def memoryOperations : List Name := [``LeanSha256.Core.Mem.get, ``LeanSha256.Core.Mem.set]

/-- What a core may use and has no compiled form of its own to judge. -/
def isOperation (f : Name) : Bool := wordOperations.contains f || memoryOperations.contains f

/-- The functions a compiled one calls that are none of these. -/
def calls (env : Environment) (f : Name) : List Name :=
  match findEnvDecl env f with
  | some (.fdecl (body := b) ..) =>
    (callsIn b).eraseDups.filter fun g => !isOperation g
  | _ => []

/-- Everything reachable from some functions by calls. -/
partial def reach (env : Environment) (from_ : List Name) (seen : NameSet := {}) : NameSet :=
  from_.foldl (fun seen f =>
    if seen.contains f then seen else reach env (calls env f) (seen.insert f)) seen

/-- What is wrong with the compiled functions reachable from some functions. -/
def judge (env : Environment) (exported : List Name) : Nat × List String :=
  let core := reach env exported
  let allowed := fun f : Name => core.contains f || isOperation f
  let wrong := core.toList.flatMap fun f =>
    let shape := match findEnvDecl env f with
      | some (.fdecl (xs := xs) (body := b) ..) =>
        (if xs.isEmpty then ["is a constant, set only by Lean's initialiser"] else []) ++
          refusedIn allowed b
      | some (.extern ..) => ["is an unknown primitive"]
      | none => ["has no compiled form"]
    let again := (reach env (calls env f)).contains f
    (shape ++ if again then ["recurses"] else []).map (s!"{f} {·}")
  (core.size, wrong)

/-- Builds a list cell. -/
def plantedCell (x : UInt64) : List UInt64 := [x]

/-- Counts without bound. -/
def plantedCount (x : UInt64) : Nat := x.toNat

/-- A table that Lean fills when a program starts. -/
def plantedTable : UInt64 := (List.range 9).foldl (fun a b => a * 3 + b.toUInt64) 1

/-- Uses it. -/
def plantedConstant (x : UInt64) : UInt64 := x + plantedTable

/-- Goes round. -/
def plantedRecursion (x : UInt64) : UInt64 := if _h : x = 0 then 0 else plantedRecursion (x >>> 1)
termination_by x.toNat
decreasing_by
  have : x.toNat ≠ 0 := fun e => _h (UInt64.toNat_inj.mp e)
  rw [UInt64.toNat_shiftRight, Nat.shiftRight_eq_div_pow]
  exact Nat.div_lt_self (by omega) (by decide)

/-- Reads memory as it was before a store. -/
def plantedShare (m : LeanSha256.Core.Mem) : LeanSha256.Core.Mem :=
  let n := m.set 0 1
  n.set 1 (m.get 0)

-- The audit refuses each planted function for its own reason, so it can refuse.
run_cmd do
  let env ← getEnv
  let planted := [(``plantedCell, "builds an object"), (``plantedCount, "unknown primitive"),
    (``plantedConstant, "is a constant"), (``plantedRecursion, "recurses"),
    (``plantedShare, "changes a reference count")]
  for (f, why) in planted do
    unless (judge env [f]).2.any fun said => (said.splitOn why).length > 1 do
      throwError m!"the audit does not refuse {f}: {(judge env [f]).2}"
  logInfo m!"compiled-core audit: {planted.length} planted functions refused"

run_cmd do
  let env ← getEnv
  let mut exported : List Name := []
  let mut misplaced : List String := []
  for h : i in [0:env.header.moduleNames.size] do
    let name := env.header.moduleNames[i]
    if (`LeanSha256).isPrefixOf name then
      for decl in env.header.moduleData[i]!.constNames do
        if isExport env decl then
          exported := decl :: exported
          unless roleOf? name == some .impl do
            misplaced := s!"{decl} is exported, but {name} is no `Impl` file" :: misplaced
  if exported.isEmpty then throwError "no exported function found: the audit read nothing"
  let (size, wrong) := judge env exported
  unless (misplaced ++ wrong).isEmpty do
    throwError m!"compiled-core audit failed:\n{"\n".intercalate (misplaced ++ wrong)}"
  logInfo m!"compiled-core audit: {exported.length} exported functions reach {size}, with no allocation, no \
    reference count and no loop"

end LeanSha256Audit
