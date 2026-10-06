# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/deliver.nix
#
# Part of modules/containers (imported by ./default.nix): the nixstorage half -- the
# `nixstorage.delivery.categories` probe, the unknown-name check behind `deliverAssertions`,
# and the category-to-mount resolution the renderer consumes. Moved here verbatim.

{
  lib,
  probeFact,
  config,
  cfg,
}:

let
  # ── nixstorage.delivery.categories: read through lib.probeFact, never imported ─────────────
  # An OPTIONS-TREE check (`options ? nixstorage && (options.nixstorage ? delivery) && ...`)
  # cannot tell "nixstorage is not composed here" from "nixstorage IS composed but
  # `delivery.categories` moved or was renamed underneath this exact read": both would land on
  # `nixstorageDeliveryDeclared = false`, silently disarming `deliverAssertions` below in the
  # second case too -- exactly the defect class `lib.probeFact` exists to close (see
  # `lib/facts.nix`'s own header). `probe.state` answers "is nixstorage composed" from `config`,
  # not from a fragile per-leaf options-tree walk, and a genuine rename additionally produces a
  # warning (`config.warnings` in ./default.nix, via the folded `factWarnings`) even on a host
  # where no container currently references
  # `deliver` at all -- the case a value-consuming assertion can never catch because nothing
  # forces it to look.
  nixstorageCategoriesProbe = probeFact {
    inherit config;
    namespace = "nixstorage.delivery";
    path = [ "categories" ];
    fallback = { };
  };
  nixstorageDeliveryDeclared = nixstorageCategoriesProbe.state != "absent";
  deliveryCategories = nixstorageCategoriesProbe.value;
  availableCategories =
    if deliveryCategories == { } then
      "(none declared)"
    else
      lib.concatStringsSep ", " (lib.attrNames deliveryCategories);

  # ── resolve `deliver`: unknown names, and the mounts that DO resolve ────────────────────────
  unknownDeliverFor = name: lib.filter (n: !(deliveryCategories ? ${n})) cfg.${name}.deliver;

  resolvedMountsFor =
    name:
    lib.filter (m: m != null) (
      map (
        n:
        if deliveryCategories ? ${n} then
          {
            source = deliveryCategories.${n}.source;
            target = deliveryCategories.${n}.home;
          }
        else
          null
      ) cfg.${name}.deliver
    );

  deliverAssertions = lib.concatMap (
    name:
    let
      unknown = unknownDeliverFor name;
    in
    lib.optional (nixstorageDeliveryDeclared && unknown != [ ]) {
      assertion = false;
      message = ''
        nixlxc.containers.${name}.deliver references categor${
          if lib.length unknown == 1 then "y" else "ies"
        } not found in
        nixstorage.delivery.categories: ${lib.concatStringsSep ", " unknown}.
        Declared categories: ${availableCategories}.

        `deliver` accepts ONLY a category name, never a host path -- so an unresolved name is
        always a build error, never a silently-dropped mount. This is the exact gap the
        legacy string-rendering implementation this module replaces could not detect at all
        (see ./default.nix's own header).
      '';
    }
  ) (lib.attrNames cfg);
in
{
  inherit
    nixstorageCategoriesProbe
    nixstorageDeliveryDeclared
    deliveryCategories
    availableCategories
    unknownDeliverFor
    resolvedMountsFor
    deliverAssertions
    ;
}
