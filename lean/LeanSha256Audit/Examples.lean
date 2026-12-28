-- SPDX-License-Identifier: MIT
import LeanSha256.Hash.Spec

/-!
# Small checks of the specification

A promise is only as good as the definitions it is written in. These run them on NIST's own examples, and the build
fails if one is wrong. `scripts/compare_nist.py` compares the linked core with many more.
-/

namespace LeanSha256Audit

open LeanSha256.Spec

/-- The hash of a text. -/
def ofText (text : String) : List UInt32 := (digest text.toUTF8.toList).words

-- One block, two blocks, the empty message, and the message of 896 bits.
#guard ofText "abc" =
  [0xba7816bf, 0x8f01cfea, 0x414140de, 0x5dae2223, 0xb00361a3, 0x96177a9c, 0xb410ff61, 0xf20015ad]
#guard ofText "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" =
  [0x248d6a61, 0xd20638b8, 0xe5c02693, 0x0c3e6039, 0xa33ce459, 0x64ff2167, 0xf6ecedd4, 0x19db06c1]
#guard ofText "" =
  [0xe3b0c442, 0x98fc1c14, 0x9afbf4c8, 0x996fb924, 0x27ae41e4, 0x649b934c, 0xa495991b, 0x7852b855]
#guard ofText ("abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmn" ++
    "hijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu") =
  [0xcf5b16a7, 0x78af8380, 0x036ce59e, 0x7b049237, 0x0b249b11, 0xe8f07a51, 0xafac4503, 0x7afee9d1]

-- The words of a hash are its bytes, the first in the lowest place.
#guard ((digest "abc".toUTF8.toList).bytes.take 9 = [0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea, 0x41])
#guard (List.range 4).map (digest "abc".toUTF8.toList).word =
  [0xeacf018fbf1678ba, 0x2322ae5dde404141, 0x9c7a1796a36103b0, 0xad1500f261ff10b4]

end LeanSha256Audit
