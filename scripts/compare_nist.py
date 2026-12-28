#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Hashes the messages of NIST's test vectors for SHA-256 with the linked core, on the host.

The archive is the one of the Cryptographic Algorithm Validation Program. It is fetched once, held to its SHA-256
by Python's `hashlib`, and never committed. `Monte` files are left out: only one hash in 1,000 of their chains is
stated.
"""

import hashlib
import pathlib
import subprocess
import sys
import tempfile
import zipfile

from rust_tools import RUST

URL = ("https://csrc.nist.gov/CSRC/media/Projects/Cryptographic-Algorithm-Validation-Program/documents/shs/"
       "shabytetestvectors.zip")
ARCHIVE_SHA256 = "929ef80b7b3418aca026643f6f248815913b60e01741a44bba9e118067f4c9b8"
KEPT = RUST / "target/nist/shabytetestvectors.zip"
# Each file, and how many messages it has.
FILES = {"SHA256ShortMsg": 65, "SHA256LongMsg": 64}


def archive():
    """Where the archive is. It is fetched unless it is there already."""
    if not KEPT.exists():
        KEPT.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["curl", "-fsSL", "--retry", "3", "-o", str(KEPT), URL], check=True)
    if hashlib.sha256(KEPT.read_bytes()).hexdigest() != ARCHIVE_SHA256:
        KEPT.unlink()
        sys.exit("the archive is not the pinned one")
    return KEPT


def pairs(text):
    """Each message of a file and its hash, in hexadecimal. The file states each length in bits."""
    length = message = None
    for line in text.splitlines():
        name, _, value = line.partition(" = ")
        if name == "Len":
            length = int(value)
        elif name == "Msg":
            message = value[:length // 4]
        elif name == "MD":
            yield message, value


def main():
    lines = []
    with zipfile.ZipFile(archive()) as files:
        for name, count in FILES.items():
            found = list(pairs(files.read(f"shabytetestvectors/{name}.rsp").decode()))
            if len(found) != count:
                sys.exit(f"{name}: {len(found)} messages, and not {count}")
            lines += [f"{message} {digest}\n" for message, digest in found]
    with tempfile.TemporaryDirectory() as directory:
        file = pathlib.Path(directory) / "nist"
        file.write_text("".join(lines))
        done = subprocess.run(["cargo", "run", "--locked", "--quiet", "--release", "-p", "lean-sha256-test", "--",
                               str(file)], cwd=RUST, capture_output=True, text=True)
    good = done.returncode == 0 and f"from elsewhere: {len(lines)} hashes agree\n" in done.stdout
    print(f"NIST's vectors: {len(lines)} hashes agree" if good else f"NIST's vectors:\n{done.stdout}{done.stderr}")
    return 0 if good else 1


if __name__ == "__main__":
    sys.exit(main())
