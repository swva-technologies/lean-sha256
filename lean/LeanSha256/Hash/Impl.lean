-- SPDX-License-Identifier: MIT
import LeanSha256.Hash.Spec

/-!
# SHA-256: the code that runs

`compress` takes a hash value and a block, and gives the next hash value. All its 64 rounds are written out, so
the compiler sees them together, keeps the words in registers and works out a round's constant beforehand. It is
inlined where it is used, so a core that keeps its words elsewhere can use it at no cost.

`compressCall` is the form that `rust/lean-sha256` links. Lean allocates to return more than one word, so it
works in twelve words of memory that the caller owns (`Mem`). Two 32-bit words travel in one 64-bit word, the first
in its high half. The hash value is four such pairs: `a` with `e`, `b` with `f`, `c` with `g` and `d` with `h`. The
block is eight more, in order.

The two `extern` definitions of `Mem` are trusted: nothing proves that the C text does what the Lean definition
beside it says. Two facts make them right.

* **Bounds.** Each access takes a proof that the index is below twelve.
* **One owner.** A store in place is right only if nothing still uses the old contents. Lean's compiler shares a
  value by changing its reference count, and the audit of the compiled form refuses that. A core that did it would not
  link either.
-/

namespace LeanSha256.Core

open LeanSha256.Spec (State)

/-! ## Memory -/

/-- The words that a block is worked on in: four of the hash value, and eight of the block. -/
structure Mem where
  /-- Their contents, in the model only. In the compiled code a `Mem` is their address. -/
  words : Vector UInt64 12

/-- Loads word `i`. -/
@[extern c inline "((uint64_t const *)#1)[#2]"]
def Mem.get (m : @& Mem) (i : UInt64) (h : i.toNat < 12 := by decide) : UInt64 := m.words[i.toNat]

/-- Stores `v` at word `i`. -/
@[extern c inline "(((uint64_t *)#1)[#2] = #3, #1)"]
def Mem.set (m : Mem) (i v : UInt64) (h : i.toNat < 12 := by decide) : Mem := ⟨m.words.set i.toNat v⟩

/-! ## Pairs and the block -/

/-- A pair, from its words. -/
@[inline] def pair (first second : UInt32) : UInt64 :=
  (first.toUInt64 <<< 32) + second.toUInt64

/-- A pair's first word. -/
@[inline] def first (p : UInt64) : UInt32 := (p >>> 32).toUInt32

/-- A pair's second word. -/
@[inline] def second (p : UInt64) : UInt32 := p.toUInt32

/-- `x` rotated right by `n`. -/
@[inline] def rotr (x n : UInt32) : UInt32 := x >>> n ||| x <<< (32 - n)

/-- Sixteen words of the schedule in a row. The first sixteen are the block. -/
structure Words where
  /-- The first word. -/
  w0 : UInt32
  /-- The second word. -/
  w1 : UInt32
  /-- The third word. -/
  w2 : UInt32
  /-- The fourth word. -/
  w3 : UInt32
  /-- The fifth word. -/
  w4 : UInt32
  /-- The sixth word. -/
  w5 : UInt32
  /-- The seventh word. -/
  w6 : UInt32
  /-- The eighth word. -/
  w7 : UInt32
  /-- The ninth word. -/
  w8 : UInt32
  /-- The tenth word. -/
  w9 : UInt32
  /-- The eleventh word. -/
  w10 : UInt32
  /-- The twelfth word. -/
  w11 : UInt32
  /-- The thirteenth word. -/
  w12 : UInt32
  /-- The fourteenth word. -/
  w13 : UInt32
  /-- The fifteenth word. -/
  w14 : UInt32
  /-- The sixteenth word. -/
  w15 : UInt32

/-! ## The rounds -/

/-- A round, with its constant `k` and its word `w` of the schedule. The majority has a form in which the next
round uses half of this round's work again. -/
@[inline] def round (s : State) (k w : UInt32) : State :=
  let t1 := s.h + (rotr s.e 6 ^^^ rotr s.e 11 ^^^ rotr s.e 25) + (s.g ^^^ (s.e &&& (s.f ^^^ s.g))) + k + w
  let t2 := (rotr s.a 2 ^^^ rotr s.a 13 ^^^ rotr s.a 22) + (s.b ^^^ ((s.a ^^^ s.b) &&& (s.b ^^^ s.c)))
  ⟨t1 + t2, s.a, s.b, s.c, s.d + t1, s.e, s.f, s.g⟩

/-- A word of the schedule, from the words 16, 15, 7 and 2 before it. -/
@[inline] def expand (w16 w15 w7 w2 : UInt32) : UInt32 :=
  (rotr w2 17 ^^^ rotr w2 19 ^^^ w2 >>> 10) + w7 + (rotr w15 7 ^^^ rotr w15 18 ^^^ w15 >>> 3) + w16

/-- The next sixteen words of the schedule. -/
@[inline] def Words.next (w : Words) : Words :=
  let n0 := expand w.w0 w.w1 w.w9 w.w14
  let n1 := expand w.w1 w.w2 w.w10 w.w15
  let n2 := expand w.w2 w.w3 w.w11 n0
  let n3 := expand w.w3 w.w4 w.w12 n1
  let n4 := expand w.w4 w.w5 w.w13 n2
  let n5 := expand w.w5 w.w6 w.w14 n3
  let n6 := expand w.w6 w.w7 w.w15 n4
  let n7 := expand w.w7 w.w8 n0 n5
  let n8 := expand w.w8 w.w9 n1 n6
  let n9 := expand w.w9 w.w10 n2 n7
  let n10 := expand w.w10 w.w11 n3 n8
  let n11 := expand w.w11 w.w12 n4 n9
  let n12 := expand w.w12 w.w13 n5 n10
  let n13 := expand w.w13 w.w14 n6 n11
  let n14 := expand w.w14 w.w15 n7 n12
  let n15 := expand w.w15 n0 n8 n13
  ⟨n0, n1, n2, n3, n4, n5, n6, n7, n8, n9, n10, n11, n12, n13, n14, n15⟩

/-- Sixteen rounds, with their constants. -/
@[inline] def sixteen (s : State) (w : Words)
    (k0 k1 k2 k3 k4 k5 k6 k7 k8 k9 k10 k11 k12 k13 k14 k15 : UInt32) : State :=
  let s := round s k0 w.w0
  let s := round s k1 w.w1
  let s := round s k2 w.w2
  let s := round s k3 w.w3
  let s := round s k4 w.w4
  let s := round s k5 w.w5
  let s := round s k6 w.w6
  let s := round s k7 w.w7
  let s := round s k8 w.w8
  let s := round s k9 w.w9
  let s := round s k10 w.w10
  let s := round s k11 w.w11
  let s := round s k12 w.w12
  let s := round s k13 w.w13
  let s := round s k14 w.w14
  let s := round s k15 w.w15
  s

/-- The next hash value, from this one and a block. -/
@[inline] def compress (s : State) (w : Words) : State :=
  let x := sixteen s w
    0x428a2f98 0x71374491 0xb5c0fbcf 0xe9b5dba5 0x3956c25b 0x59f111f1 0x923f82a4 0xab1c5ed5
    0xd807aa98 0x12835b01 0x243185be 0x550c7dc3 0x72be5d74 0x80deb1fe 0x9bdc06a7 0xc19bf174
  let w := w.next
  let x := sixteen x w
    0xe49b69c1 0xefbe4786 0x0fc19dc6 0x240ca1cc 0x2de92c6f 0x4a7484aa 0x5cb0a9dc 0x76f988da
    0x983e5152 0xa831c66d 0xb00327c8 0xbf597fc7 0xc6e00bf3 0xd5a79147 0x06ca6351 0x14292967
  let w := w.next
  let x := sixteen x w
    0x27b70a85 0x2e1b2138 0x4d2c6dfc 0x53380d13 0x650a7354 0x766a0abb 0x81c2c92e 0x92722c85
    0xa2bfe8a1 0xa81a664b 0xc24b8b70 0xc76c51a3 0xd192e819 0xd6990624 0xf40e3585 0x106aa070
  let w := w.next
  let x := sixteen x w
    0x19a4c116 0x1e376c08 0x2748774c 0x34b0bcb5 0x391c0cb3 0x4ed8aa4a 0x5b9cca4f 0x682e6ff3
    0x748f82ee 0x78a5636f 0x84c87814 0x8cc70208 0x90befffa 0xa4506ceb 0xbef9a3f7 0xc67178f2
  ⟨x.a + s.a, x.b + s.b, x.c + s.c, x.d + s.d, x.e + s.e, x.f + s.f, x.g + s.g, x.h + s.h⟩

/-- `compress` on memory: words 0 to 3 are the hash value, and 4 to 11 the block, which stays as it is. -/
@[export lean_sha256_compress]
def compressCall (m : Mem) : Mem :=
  let p0 := m.get 0
  let p1 := m.get 1
  let p2 := m.get 2
  let p3 := m.get 3
  let p4 := m.get 4
  let p5 := m.get 5
  let p6 := m.get 6
  let p7 := m.get 7
  let p8 := m.get 8
  let p9 := m.get 9
  let p10 := m.get 10
  let p11 := m.get 11
  let s := compress
    ⟨first p0, first p1, first p2, first p3, second p0, second p1, second p2, second p3⟩
    ⟨first p4, second p4, first p5, second p5, first p6, second p6, first p7, second p7,
      first p8, second p8, first p9, second p9, first p10, second p10, first p11, second p11⟩
  let m := m.set 0 (pair s.a s.e)
  let m := m.set 1 (pair s.b s.f)
  let m := m.set 2 (pair s.c s.g)
  m.set 3 (pair s.d s.h)

/-! ## Before and after the blocks -/

/-- The number of blocks of a message of `length` bytes once it is padded. -/
@[inline, export lean_sha256_blocks]
def blocks (length : UInt64) : UInt64 :=
  (length >>> 6) + (if length &&& 63 < 56 then 1 else 2)

/-- Pair `index` of the padded message. `word` is that pair of the message; it
may hold anything where the message has ended. -/
@[inline, export lean_sha256_input]
def input (word index length : UInt64) : UInt64 :=
  if index < length >>> 3 then word
  else if index == length >>> 3 then
    -- The message's last bytes, a 1 bit and zeros.
    let free : UInt64 := 63 - ((length &&& (7 : UInt64)) <<< (3 : UInt64))
    (((word >>> 1 >>> free) <<< 1) + 1) <<< free
  else if index &&& 7 == 7 then length <<< 3
  else 0

/-- Pair `i` of the hash value every message starts from. -/
@[inline, export lean_sha256_initial]
def initial (i : UInt64) : UInt64 :=
  if i == 0 then 0x6a09e667510e527f
  else if i == 1 then 0xbb67ae859b05688c
  else if i == 2 then 0x3c6ef3721f83d9ab
  else 0xa54ff53a5be0cd19

/-- A word's bytes in the opposite order. -/
@[inline] def reverse (w : UInt32) : UInt32 :=
  w <<< 24 + (w >>> 8) <<< 24 >>> 8 + (w >>> 16) <<< 24 >>> 16 + w >>> 24

/-- Two neighbouring words of the hash as `State.word` has them, from the
pairs they are in. `half` is 0 for the pairs' first words and 1 for their
second. -/
@[inline, export lean_sha256_output]
def output (p q half : UInt64) : UInt64 :=
  if half == 0 then pair (reverse (first q)) (reverse (first p))
  else pair (reverse (second q)) (reverse (second p))

end LeanSha256.Core
