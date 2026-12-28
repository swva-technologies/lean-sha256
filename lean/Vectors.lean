-- SPDX-License-Identifier: MIT
import LeanSha256.Hash.Spec

/-!
# Vectors

Prints what the specification says, for the test program `rust/lean-sha256-test`. This file does not import the core.

With `functions`, a line is the number of a function of the core, the words that it takes and its answer.
Function 0 is `compress`, with the twelve words it is given and the first four it leaves, 1 `input`, 2 `blocks`,
3 `initial` and 4 `output`. With `hashes`, a line
is the four words of a hash and then the bytes of the message.
-/

open LeanSha256.Spec

/-- Two words in one, the first in its high half. -/
def both (x y : UInt32) : UInt64 := UInt64.ofNat (x.toNat * 2 ^ 32 + y.toNat)

/-- The state whose pairs are these. -/
def stateOf (ae bf cg dh : UInt64) : State :=
  let first := fun p : UInt64 => UInt32.ofNat (p.toNat / 2 ^ 32)
  let second := fun p : UInt64 => UInt32.ofNat p.toNat
  ⟨first ae, first bf, first cg, first dh, second ae, second bf, second cg, second dh⟩

/-- The next word of a sequence that looks random. -/
def next (x : UInt64) : UInt64 :=
  let x := x ^^^ (x <<< 13)
  let x := x ^^^ (x >>> 7)
  x ^^^ (x <<< 17)

/-- `n` words that look random. -/
def scattered (seed : UInt64) : Nat → List UInt64
  | 0 => []
  | n + 1 => seed :: scattered (next seed) n

/-- Prints numbers with spaces between them. -/
def line (numbers : List UInt64) : IO Unit := IO.println (" ".intercalate (numbers.map toString))

/-- Prints the vectors of twelve words. -/
def block (words : List UInt64) : IO Unit := do
  if let p0 :: p1 :: p2 :: p3 :: rest := words then
    let s := stateOf p0 p1 p2 p3
    let next := compress s fun i =>
      let p := (rest.getD (i / 2) 0).toNat
      .ofNat (if i % 2 = 0 then p / 2 ^ 32 else p)
    line (0 :: words ++ [both next.a next.e, both next.b next.f, both next.c next.g, both next.d next.h])
    line [4, p0, p1, 0, s.word 0]
    line [4, p0, p1, 1, s.word 2]

/-- Prints the vectors of all functions. -/
def functions : IO Unit := do
  for seed in scattered 0x9e3779b97f4a7c15 1024 do block (scattered seed 12)
  let simple := [0, 1, 0x80000000, 0x100000000, 0x8000000000000000, 0xffffffff, 0xffffffffffffffff]
  for x in simple do
    for y in simple do
      for i in List.range 12 do block ((List.replicate 12 x).set i y)
  line [3, 0, both initial.a initial.e]
  line [3, 1, both initial.b initial.f]
  line [3, 2, both initial.c initial.g]
  line [3, 3, both initial.d initial.h]
  for length in List.range 200 do
    -- The message's bytes, and bytes past its end that are not its own.
    let words := scattered (0x123456789abcdef + .ofNat length) 32
    let byte := fun i => UInt8.ofNat ((words.getD (i / 8) 0).toNat / 2 ^ (8 * (7 - i % 8)))
    let padded := pad ((List.range length).map byte)
    line [2, .ofNat length, .ofNat (padded.length / 64)]
    for i in List.range (padded.length / 8) do
      line [1, words.getD i 0, .ofNat i, .ofNat length,
        both (wordAt padded (8 * i)) (wordAt padded (8 * i + 4))]
  -- The longest messages that the standard allows.
  for length in [2 ^ 32, 2 ^ 61 - 1, 2 ^ 61 - 8, 2 ^ 61 - 9] do
    line [2, .ofNat length, .ofNat (length / 64 + if length % 64 < 56 then 1 else 2)]

/-- Prints a message of every length up to four blocks. -/
def hashes : IO Unit := do
  for length in List.range 257 do
    let message := (List.range length).map fun i =>
      UInt8.ofNat ((i * i + 7) * (length + 3) * 40503 / 64)
    let hash := digest message
    line ((List.range 4).map hash.word ++ message.map (·.toUInt64))

/-- Entry point. -/
def main : List String → IO UInt32
  | ["functions"] => functions *> pure 0
  | ["hashes"] => hashes *> pure 0
  | _ => IO.eprintln "say `functions` or `hashes`" *> pure 1
