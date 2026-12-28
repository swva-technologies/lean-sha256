#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Runs the test program under QEMU, on an emulated Cortex-A76: the core against its specification, and what it costs."""

import subprocess
import sys

from rust_tools import build

# With `-icount`, the counts of instructions are exact.
MACHINE = ["qemu-system-aarch64", "-M", "virt", "-cpu", "cortex-a76", "-m", "128M", "-smp", "1", "-icount", "shift=0",
           "-nodefaults", "-nographic", "-semihosting-config", "enable=on,target=native", "-kernel"]
WANTED = ["functions: 10808 answers agree\n", "whole hashes: 257 answers agree\n", "65536 bytes: "]


def main():
    program = build("strict", "-p", "lean-sha256-test") / "lean-sha256-test"
    done = subprocess.run([*MACHINE, str(program)], capture_output=True, text=True, timeout=120)
    # QEMU prints what the program says on one or the other.
    said = done.stdout + done.stderr
    missing = [text for text in WANTED if text not in said]
    print(said, end="")
    good = done.returncode == 0 and not missing
    print("on the target: right" if good else f"on the target: FAILED, exit {done.returncode}, no {missing}")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
