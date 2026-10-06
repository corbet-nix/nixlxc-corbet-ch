# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-idmap.nix — `idmap.base` resolution against the REAL nixiam posix module (both directions, never silent).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  buildFails,
  configText,
  baseHost,
  posixModule,
  cfg-idmap-resolved,
}:
[
  # --- idmap: resolves for real against nixiam's own posix module ------------------
  (check "idmap/resolved-lines-rendered" (
    let
      text = configText cfg-idmap-resolved "example-container";
    in
    lib.hasInfix "lxc.idmap = u 0 100000 65536" text && lib.hasInfix "lxc.idmap = g 0 100000 65536" text
  ) "text: ${configText cfg-idmap-resolved "example-container"}")

  # --- idmap: unresolved name fails REGARDLESS of whether nixiam is declared -------
  # The asymmetry with `deliver` stated once, and checked twice: a missing mount is a
  # safe empty default; a silently-more-privileged container is not, so this assertion
  # is never gated on nixiam's presence the way deliver's is on nixstorage's.
  (check "idmap/unresolved-fails-when-nixiam-declared"
    (buildFails [
      baseHost
      posixModule
      {
        nixiam.posix.identities.container-base = {
          uid = 100000;
        };
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          idmap.base = "not-a-real-identity";
        };
      }
    ])
    "expected an unresolved idmap.base to fail evaluation when nixiam.posix.identities is declared, but it succeeded"
  )

  (check "idmap/unresolved-fails-when-nixiam-entirely-absent"
    (buildFails [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          idmap.base = "container-base";
        };
      }
    ])
    "expected idmap.base referencing a name to fail evaluation even when nixiam is not imported at all (unlike deliver, this must NEVER pass silently), but it succeeded"
  )

  # --- idmap left at its null default never fails, with or without nixiam ---------
  (check "idmap/unset-never-fails-without-nixiam" (
    !(buildFails [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
        };
      }
    ])
  ) "a container that never sets idmap.base must build fine on a host with no nixiam at all")

]
