#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Breaks what each gate checks, in a copy of the tree, and expects the gate to fail.

With words after it, it tries only the faults whose names hold one of them.
"""

import pathlib
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

ROOT = pathlib.Path(__file__).resolve().parent.parent
HYGIENE = [sys.executable, "scripts/hygiene.py", "."]
DEPENDENCIES = [sys.executable, "scripts/check_dependencies.py"]
UNSAFE = [sys.executable, "scripts/check_unsafe.py"]
NIST = [sys.executable, "scripts/compare_nist.py"]
TARGET = [sys.executable, "scripts/test_core.py"]
LEAN = ["lake", "build", "LeanSha256Audit"]
# As `check.sh` runs it, since a cached build does not see a file that nothing imports.
AUDIT = ["lake", "env", "lean", "lean/LeanSha256Audit/Audit.lean"]
EXAMPLES = ["lake", "build", "LeanSha256Audit.Examples"]
LAYOUT = ["lake", "build", "LeanSha256Audit.Layout"]
COMPILED = ["lake", "build", "LeanSha256Audit.Compiled"]
CARGO = ["cargo", "--config", "term.quiet=true"]
FACE = [*CARGO, "build", "--manifest-path", "rust/Cargo.toml", "-p", "lean-sha256"]
REPLAY = [*CARGO, "run", "--manifest-path", "rust/Cargo.toml", "-p", "lean-sha256-test"]
UNIT = "lean/LeanSha256/Hash/"
SPEC, IMPL, REFINEMENT = UNIT + "Spec.lean", UNIT + "Impl.lean", UNIT + "Refinement.lean"
KEPT = "lean/LeanSha256Audit/Kept.lean"
FACE_CODE, FACE_BUILD = "rust/lean-sha256/src/lib.rs", "rust/lean-sha256/build.rs"
HEADER = "-- SPDX-License-Identifier: MIT\n"
DOC = "/-- Planted. -/\n"
THEOREM = DOC + "theorem planted : True := trivial\n"
EXPORT = DOC + "@[export lean_sha256_planted] "


def append(name, text):
    return lambda tree: (tree / name).write_text((tree / name).read_text() + text)


def replace(name, old, new):
    def change(tree):
        text = (tree / name).read_text()
        assert old in text, f"{name} no longer holds {old!r}"
        (tree / name).write_text(text.replace(old, new, 1))
    return change


def plant_module(name, text, imported=True):
    """Adds a module of a unit of its own, `LeanSha256.Planted`, and has the library import it."""
    def change(tree):
        file = tree / "lean/LeanSha256/Planted" / (name + ".lean")
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(HEADER + text)
        if imported:
            replace("lean/LeanSha256.lean", "import ", f"import LeanSha256.Planted.{name}\nimport ")(tree)
    return change


def plant_core(text, words):
    """Adds an exported function to the core, and to the functions that its Rust face links."""
    def change(tree):
        append(IMPL, text)(tree)
        replace(FACE_BUILD, "[(&str, &[&str]); 4] = [", f'[(&str, &[&str]); 5] = [("lean_sha256_planted", &{words}),')(tree)
    return change


def plant_crate(path, name, workspace):
    """Makes a crate and lets the face use it, and updates the lock file as its author would."""
    def change(tree):
        (tree / "rust" / path / "src").mkdir(parents=True)
        (tree / "rust" / path / "src/lib.rs").write_text("")
        (tree / "rust" / path / "Cargo.toml").write_text(f'[package]\nname = "{name}"\n{workspace}')
        append("rust/lean-sha256/Cargo.toml", f'\n[dependencies.{name}]\npath = "../{path}"\n')(tree)
        subprocess.run(["cargo", "metadata", "--offline", "--format-version", "1"],
                       cwd=tree / "rust", check=True, capture_output=True)
    return change


# What is planted, how, the gate, and what the gate must say.
CASES = [
    ("a session link", append("README.md", "claude.ai/code/" + "session_0123\n"), HYGIENE, "private session"),
    ("no license header", replace("SECURITY.md", "SPDX", "XXXX"), HYGIENE, "SECURITY.md: no `SPDX"),
    ("a trailing space", append("README.md", "x \n"), HYGIENE, "trailing space"),
    ("another version", replace("lakefile.toml", 'version = "', 'version = "9'), HYGIENE, "states version"),
    ("a Lean package", replace("lake-manifest.json", '"packages": []', '"packages": [{"name": "planted"}]'),
     DEPENDENCIES, "Lean package planted"),
    ("a required package", append("lakefile.toml", '[[require]]\nname = "planted"\n'), DEPENDENCIES, "requires planted"),
    ("a crate from outside", plant_crate("../planted", "planted", "[workspace]\n"),
     DEPENDENCIES, "crate planted comes from outside"),
    ("a crate used where it may not be",
     lambda tree: (replace("rust/Cargo.toml", '"lean-sha256", ', '"lean-sha256", "other", ')(tree),
                   plant_crate("other", "other", "")(tree)),
     DEPENDENCIES, "crate lean-sha256 may not use other"),
    ("unsafe where it may not be",
     append("rust/lean-sha256-test/src/replay.rs", "/// Planted.\n/// # Safety\n/// None.\npub(crate) unsafe fn planted() {}\n"),
     UNSAFE, "lean-sha256-test/src/replay.rs: `unsafe` is not allowed here"),
    ("a listed file with no unsafe",
     replace("scripts/check_unsafe.py", "ALLOWED = {", 'ALLOWED = {"lean-sha256/src/lib.rs",'), UNSAFE, "the compiler sees no `unsafe`"),
    ("an axiom", append(KEPT, DOC + "axiom planted : False\n"), LEAN, "is an axiom declaration"),
    ("a sorry", append(KEPT, DOC + "theorem planted : 1 = 2 := sorry\n"), LEAN, "sorry"),
    ("native_decide", append(KEPT, DOC + "theorem planted : 2 = 2 := by native_decide\n"), LEAN, "depends on"),
    ("a promise that is assumed",
     append(KEPT, DOC + "theorem planted (h : LeanSha256.Spec.Promise LeanSha256.Refinement.hash) :\n"
            "    LeanSha256.Spec.Promise LeanSha256.Refinement.hash := h\n"),
     LEAN, "concludes a promise from an assumption"),
    ("a promise kept by a stand-in",
     append(KEPT, "open LeanSha256.Spec in\n" + DOC + "noncomputable def standIn (load : Nat → UInt64) (length : UInt64) : List UInt64 :=\n"
            "  open Classical in if h : ∃ m, Loads load m ∧ m.length < 2 ^ 61 ∧ UInt64.ofNat m.length = length then\n"
            "    (List.range 4).map (digest h.choose).word else []\n"
            "open LeanSha256.Spec in\n" + DOC + "theorem planted : Promise standIn := by\n"
            "  constructor\n  intro load m hl hm\n"
            "  have h : ∃ m', Loads load m' ∧ m'.length < 2 ^ 61 ∧ UInt64.ofNat m'.length = .ofNat m.length := ⟨m, hl, hm, rfl⟩\n"
            "  have ⟨a, b, c⟩ := h.choose_spec\n"
            "  have e : h.choose.length = m.length := by\n"
            "    have := congrArg UInt64.toNat c\n"
            "    rwa [UInt64.toNat_ofNat', UInt64.toNat_ofNat', Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at this\n"
            "  have same : h.choose = m := by\n"
            "    refine List.ext_getElem e fun i p q => UInt8.toNat_inj.mp ?_\n"
            "    have x := a (i / 8) (i % 8) (by omega) (by omega)\n"
            "    have y := hl (i / 8) (i % 8) (by omega) (by omega)\n"
            "    simp only [Nat.div_add_mod] at x y\n    rw [← x, ← y]\n"
            "  simp only [standIn, dite_eq_left h, same]\n"),
     LEAN, "planted is not about a running core"),
    ("no docstring", append(IMPL, "def LeanSha256.planted : Nat := 0\n"), LEAN, "missing doc"),
    ("an outside import", plant_module("Spec", "import Lean\n" + THEOREM), LEAN, "is reachable from LeanSha256"),
    ("a file nothing imports", plant_module("Spec", THEOREM, imported=False), AUDIT, "is not imported from"),
    ("a specification that rests on code", plant_module("Spec", "import LeanSha256.Hash.Impl\n" + THEOREM),
     LAYOUT, "LeanSha256.Planted.Spec may not import LeanSha256.Hash.Impl"),
    ("a refinement that rests on more than it needs",
     plant_module("Refinement", "import LeanSha256.Hash.Theorems\n" + THEOREM),
     LAYOUT, "LeanSha256.Planted.Refinement may not import LeanSha256.Hash.Theorems"),
    ("a module outside the layout", plant_module("Notes", THEOREM), LAYOUT, "LeanSha256.Planted.Notes is outside the layout"),
    ("an empty file", plant_module("Spec", ""), LAYOUT, "LeanSha256.Planted.Spec is empty"),
    ("a specification that is linked", append(SPEC, EXPORT + "def LeanSha256.planted (x : UInt64) : UInt64 := x + 1\n"),
     COMPILED, "is no `Impl` file"),
    ("a core that recurses",
     append(IMPL, EXPORT + "def LeanSha256.planted (x : UInt64) : UInt64 :=\n"
            "  if h : x = 0 then 0 else LeanSha256.planted (x >>> 1) + 1\ntermination_by x.toNat\ndecreasing_by\n"
            "  have : x.toNat ≠ 0 := fun e => h (UInt64.toNat_inj.mp e)\n"
            "  rw [UInt64.toNat_shiftRight, Nat.shiftRight_eq_div_pow]\n  exact Nat.div_lt_self (by omega) (by decide)\n"),
     COMPILED, "recurses"),
    ("a core that quotes text in C",
     append(IMPL, DOC + '@[extern c inline "(#1 + 1)"]\ndef LeanSha256.text (x : UInt64) : UInt64 := x + 1\n' +
            EXPORT + "def LeanSha256.planted (x : UInt64) : UInt64 := LeanSha256.text x\n"),
     COMPILED, "LeanSha256.text is an unknown primitive"),
    ("a core that allocates",
     plant_core(EXPORT + "def LeanSha256.planted (x : UInt64) : UInt64 := (toString x).length.toUInt64\n", '["x"]'),
     FACE, "does not stand alone"),
    ("a core with a constant",
     plant_core(DOC + "def LeanSha256.table : UInt64 := (List.range 9).foldl (fun a b => a * 3 + b.toUInt64) 1\n" +
                EXPORT + "def LeanSha256.planted (x : UInt64) : UInt64 := x + LeanSha256.table\n", '["x"]'),
     FACE, "writable data"),
    ("a function of another type", replace(FACE_BUILD, '&["i"]', '&["i", "j"]'), FACE, "lean_sha256_initial is not"),
    ("a function of a block's of another type", replace(FACE_BUILD, "typed(name, PAIRS.len())", "typed(name, 11)"),
     FACE, "lean_sha256_next_ae is not"),
    ("words of a hash value in the wrong order",
     replace(FACE_BUILD, '"lean_sha256_next_ae",\n    "lean_sha256_next_bf"', '"lean_sha256_next_bf",\n    "lean_sha256_next_ae"'),
     REPLAY, "functions: after 0 answers, one differs"),
    ("functions that each do the rounds", replace(FACE_BUILD, "__attribute__((flatten)) ", ""), TARGET, "over budget"),
    ("a core with a wrong constant", replace(IMPL, "0x428a2f98", "0x428a2f99"), FACE, "Hash/Refinement.lean"),
    ("a core with a wrong length", replace(IMPL, "== 7 then length <<< 3", "== 7 then length"), FACE, "Hash/Refinement.lean"),
    ("a wrong constant in the specification too",
     lambda tree: (replace(IMPL, "0x428a2f98", "0x428a2f99")(tree), replace(SPEC, "0x428a2f98", "0x428a2f99")(tree)),
     EXAMPLES, "Examples.lean"),
    ("a wrong constant, by the standard's definition", replace(SPEC, "0xc67178f2]", "0xc67178f3]"),
     ["lake", "build", "LeanSha256.Hash.Theorems"], "Hash/Theorems.lean"),
    ("a loop that reads the wrong words", replace(FACE_CODE, "block.wrapping_mul(8)", "block.wrapping_mul(7)"),
     REPLAY, "whole hashes: after 56 answers, one differs"),
    ("an answer that is not the specification's", replace("lean/Vectors.lean", "line [4, p0, p1, 1,", "line [4, p1, p0, 1,"),
     REPLAY, "functions: after 2 answers, one differs"),
    ("vectors that are lost", replace("lean/Vectors.lean", "List.range 257", "List.range 256"),
     REPLAY, "whole hashes: after 256 answers, one differs"),
    ("a loop that is wrong for long messages only",
     replace(FACE_CODE, "for block in 0..linked::lean_sha256_blocks(length) {", "for block in 0..linked::lean_sha256_blocks(length).min(9) {"),
     NIST, "hashes, one differs"),
    ("another archive than NIST's", replace("scripts/compare_nist.py", 'ARCHIVE_SHA256 = "9', 'ARCHIVE_SHA256 = "8'),
     NIST, "the archive is not the pinned one"),
    ("a core that costs too much", replace("rust/lean-sha256-test/src/bare_metal.rs", "BUDGET: u64 = 35", "BUDGET: u64 = 30"),
     TARGET, "over budget"),
]


def run(case):
    """What the gate missed, or `None` if it caught the fault."""
    _, change, gate, expected = case
    with tempfile.TemporaryDirectory() as directory:
        tree = pathlib.Path(directory) / "tree"
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns(".git", "target", "__pycache__"))
        subprocess.run(["git", "init", "-q"], cwd=tree, check=True)
        change(tree)
        done = subprocess.run(gate, cwd=tree, capture_output=True, text=True)
    said = done.stdout + done.stderr
    if done.returncode != 0 and expected in said:
        return None
    return f"exit {done.returncode}, expected {expected!r} in:\n{said[-2000:]}"


def main():
    chosen = [case for case in CASES if not sys.argv[1:] or any(w in case[0] for w in sys.argv[1:])]
    failed = 0
    with ThreadPoolExecutor(max_workers=4) as pool:
        for case, missed in zip(chosen, pool.map(run, chosen)):
            failed += missed is not None
            print(f"MISSED  {case[0]}: {missed}" if missed else f"ok      {case[0]}")
    print(f"gates: {len(chosen) - failed} of {len(chosen)} planted faults caught")
    return 1 if failed or not chosen else 0


if __name__ == "__main__":
    sys.exit(main())
