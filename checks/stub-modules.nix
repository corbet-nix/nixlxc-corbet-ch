# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/stub-modules.nix
#
# The RENAMED decoys only -- NOT the real nixstorage/nixiam/nixhost, and no longer any
# positive stand-in either. The positive cases (`nixstorage.delivery.categories`,
# `nixiam.posix.identities`, `nixhost.environments` composed with their real, faithful shape)
# are exercised against the REAL sibling modules, passed into `checks/default.nix` as
# `deliveryModule`/`posixModule`/`nixhostModule` from checks-only flake inputs (see flake.nix)
# -- a hand-kept copy of a sibling's option shape silently stops matching the original the
# day that shape evolves, while the real module cannot drift from itself. That is the same
# precedent nixstorage's own `checks/default.nix` follows composing the real nixiam flake.
#
# What remains here is what no real repo can provide: each sibling's real option surface,
# RENAMED -- proving state (c), "composed but moved", actually warns through the real module.
# See the bottom of this file.
{ lib }:

{
  # ── THE DECOYS: each sibling's real option surface, renamed ────────────────────────────────
  #
  # `checks/default.nix`'s `factWiringResults` composes these ALONGSIDE `modules/containers`
  # (never instead of it) to prove state (c) -- "the sibling namespace IS composed, but the exact
  # leaf this repo reads moved" -- actually fires as a warning through the real
  # `lib.probeFact`-wired module, not merely in `lib/facts.nix`'s own function-level tests. Each
  # one composes the SAME top-level namespace (`nixstorage`/`nixiam`/`nixhost`) the real sibling
  # would, so `config ? <namespace>` reads true -- state (a), "not composed at all", must NOT be
  # what these fixtures exercise -- while the specific path this repo's own probes read
  # (`delivery.categories`/`posix.identities`/`environments`) is missing, renamed to a plausible
  # neighbour.
  nixstorageDeliveryRenamedStub = { ... }: {
    options.nixstorage.delivery.mounts = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Stand-in for nixstorage having renamed delivery.categories to delivery.mounts.";
    };
  };

  nixiamPosixRenamedStub = { ... }: {
    options.nixiam.posix.accounts = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Stand-in for nixiam having renamed posix.identities to posix.accounts.";
    };
  };

  nixhostEnvironmentsRenamedStub = { ... }: {
    options.nixhost.workloads = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = "Stand-in for nixhost having renamed environments to workloads.";
    };
  };
}
