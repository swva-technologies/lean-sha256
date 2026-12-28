<!-- SPDX-License-Identifier: MIT -->
# Security policy

Odo and lean-boot decide what may start by a hash that this code computes.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's "Report a vulnerability" on this repository. Include the commit, a
description, and a reproducer if you have one.

## In scope

- A message whose hash is not the one of FIPS 180-4, or that makes the code panic or read past its end.
- A promise in `lean/LeanSha256/Hash/Spec.lean` that does not mean what its comment says, or that holds only because its
  conditions cannot be met.
- A way past a gate: an axiom, a `sorry`, an outside dependency or `unsafe` code that it does not catch.
- A weakness in the build or CI.

The hash is for public files. The code has no branch and no table that depends on a message's bytes, but nobody has
proved or measured that its time does not depend on them, so do not rely on it for secrets.

## Supported versions

Only the latest version and `main`.
