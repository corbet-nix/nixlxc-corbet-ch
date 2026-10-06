# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/idmap.nix
#
# Part of modules/containers (imported by ./default.nix): the nixiam half -- the
# `nixiam.posix.identities` probe (plus the UPG `identGid` rule and the not-imported hint)
# and the ALWAYS-required `idmap.base` resolution behind `idmapAssertions`. Moved verbatim.

{
  lib,
  probeFact,
  config,
  cfg,
}:

let
  # ── nixiam.posix.identities: read through lib.probeFact, never imported ───────────────────
  # Same idiom, one repo over (see deliver.nix for the nixstorage half). Unlike `deliver`, an
  # `idmap.base` that fails to resolve is
  # ALWAYS a build error once a container actually sets it (see `idmapAssertions` below) --
  # there is no "silent when nixiam is absent" carve-out here, because the failure mode is not
  # "a mount is missing" (nixstorage's case, a safe empty default) but "a container silently
  # stays MORE privileged than declared", which must never pass quietly. `nixiamPosixDeclared`
  # comes from `probe.state`, not an options-tree walk, for the same reason as the nixstorage
  # probe above: an options-tree walk would report "nixiam not imported" even when nixiam WAS
  # imported and only `posix.identities` had moved, a wrong message pointing at the wrong fix.
  nixiamPosixProbe = probeFact {
    inherit config;
    namespace = "nixiam.posix";
    path = [ "identities" ];
    fallback = { };
  };
  nixiamPosixDeclared = nixiamPosixProbe.state != "absent";
  posixIdentities = nixiamPosixProbe.value;
  availableIdentities =
    if posixIdentities == { } then
      "(none declared)"
    else
      lib.concatStringsSep ", " (lib.attrNames posixIdentities);

  # Mirrors nixiam.posix's own private `resolvedGid` (modules/posix.nix): an unset `gid` is a
  # User Private Group, numerically equal to `uid`. Duplicated here rather than imported --
  # three lines of pure arithmetic on a value this module already has in hand, not worth a
  # cross-repo function-sharing mechanism neither repo otherwise needs (same reasoning
  # nixstorage's own `reconciler.nix` gives for its identical duplication).
  identGid = ident: if ident.gid == null then ident.uid else ident.gid;

  notImportedHint = ''

    nixiam does not appear to be composed into this configuration at all (checked via
    lib.probeFact against the `nixiam` namespace). Either import it alongside nixlxc, or
    leave idmap.base unset to keep this container privileged, with no idmap at all.'';

  # ── resolve `idmap.base`: ALWAYS required to resolve once set, present or not ───────────────
  idmapBaseUnresolvedFor =
    name: cfg.${name}.idmap.base != null && !(posixIdentities ? ${cfg.${name}.idmap.base});

  idmapAssertions = lib.concatMap (
    name:
    lib.optional (idmapBaseUnresolvedFor name) {
      assertion = false;
      message = ''
        nixlxc.containers.${name}.idmap.base = "${cfg.${name}.idmap.base}" is not a name in
        nixiam.posix.identities. Declared identities: ${availableIdentities}.${
          lib.optionalString (!nixiamPosixDeclared) notImportedHint
        }
      '';
    }
  ) (lib.attrNames cfg);

  resolvedIdmapFor =
    name:
    let
      base = cfg.${name}.idmap.base;
    in
    if base == null then
      null
    else if posixIdentities ? ${base} then
      let
        ident = posixIdentities.${base};
      in
      {
        hostUidBase = ident.uid;
        hostGidBase = identGid ident;
        count = cfg.${name}.idmap.count;
      }
    else
      null; # unresolved -- idmapAssertions above fails the build before this is ever rendered for real
in
{
  inherit
    nixiamPosixProbe
    nixiamPosixDeclared
    posixIdentities
    availableIdentities
    identGid
    notImportedHint
    idmapBaseUnresolvedFor
    idmapAssertions
    resolvedIdmapFor
    ;
}
