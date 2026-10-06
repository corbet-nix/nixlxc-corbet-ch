# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-fact-wiring.nix — `lib.probeFact` through the real module: faithful/absent silent, renamed-shape warns (decoys only).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  buildFails,
  stubs,
  baseHost,
  quietContainer,
  cfg-facts-all-faithful,
  cfg-facts-none-composed,
  cfg-facts-nixstorage-renamed,
  cfg-facts-nixiam-renamed,
  cfg-facts-nixhost-renamed,
}:
[
  # --- fact-wiring: lib.probeFact through the real module, not just lib/facts.nix's own ---
  (check "fact-wiring/all-siblings-faithful-has-no-warnings" (cfg-facts-all-faithful.warnings == [ ])
    "got warnings=${builtins.toJSON cfg-facts-all-faithful.warnings}, expected none: every sibling composed with its real, un-renamed shape must produce zero warnings"
  )

  (check "fact-wiring/no-siblings-composed-has-no-warnings" (cfg-facts-none-composed.warnings == [ ])
    "got warnings=${builtins.toJSON cfg-facts-none-composed.warnings}, expected none: state (a) -- nothing imported at all -- must stay silent"
  )

  (check "fact-wiring/nixstorage-delivery-renamed-warns-exactly-once"
    (
      let
        w = cfg-facts-nixstorage-renamed.warnings;
      in
      lib.length w == 1
      && lib.hasInfix "nixstorage.delivery.categories" (lib.head w)
      && lib.hasInfix "nixstorage" (lib.head w)
    )
    "got warnings=${builtins.toJSON cfg-facts-nixstorage-renamed.warnings}, expected exactly one, naming nixstorage.delivery.categories -- the decoy renames it to nixstorage.delivery.mounts while nixstorage itself IS composed, and no container references deliver at all, so nothing but the probe itself can be the source"
  )

  (check "fact-wiring/nixstorage-delivery-renamed-does-not-fail-the-build"
    (
      !(buildFails [
        baseHost
        stubs.nixstorageDeliveryRenamedStub
        quietContainer
      ])
    )
    "state (c) must warn, not fail the build -- lib.probeFact defaults to mode = \"warn\", never \"assert\", for these three reads"
  )

  (check "fact-wiring/nixiam-posix-renamed-warns-exactly-once"
    (
      let
        w = cfg-facts-nixiam-renamed.warnings;
      in
      lib.length w == 1
      && lib.hasInfix "nixiam.posix.identities" (lib.head w)
      && lib.hasInfix "nixiam" (lib.head w)
    )
    "got warnings=${builtins.toJSON cfg-facts-nixiam-renamed.warnings}, expected exactly one, naming nixiam.posix.identities -- the decoy renames it to nixiam.posix.accounts while nixiam itself IS composed, and no container sets idmap.base at all"
  )

  (check "fact-wiring/nixiam-posix-renamed-does-not-fail-the-build" (
    !(buildFails [
      baseHost
      stubs.nixiamPosixRenamedStub
      quietContainer
    ])
  ) "state (c) must warn, not fail the build, same as the nixstorage case above")

  (check "fact-wiring/nixhost-environments-renamed-warns-exactly-once"
    (
      let
        w = cfg-facts-nixhost-renamed.warnings;
      in
      lib.length w == 1
      && lib.hasInfix "nixhost.environments" (lib.head w)
      && lib.hasInfix "nixhost" (lib.head w)
    )
    "got warnings=${builtins.toJSON cfg-facts-nixhost-renamed.warnings}, expected exactly one, naming nixhost.environments -- the decoy renames it to nixhost.workloads while nixhost itself IS composed, and example-container has no matching nixhost.environments entry to trip kindAssertions on top"
  )

  (check "fact-wiring/nixhost-environments-renamed-does-not-fail-the-build" (
    !(buildFails [
      baseHost
      stubs.nixhostEnvironmentsRenamedStub
      quietContainer
    ])
  ) "state (c) must warn, not fail the build, same as the two cases above")
]
