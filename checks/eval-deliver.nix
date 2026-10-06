# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-deliver.nix — `deliver` resolution against the REAL nixstorage delivery module (both directions, plus silent-absent).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  buildFails,
  configText,
  baseHost,
  deliveryModule,
  cfg-deliver-resolved,
  cfg-deliver-nixstorage-absent,
}:
[
  # --- deliver: resolves for real against nixstorage's own delivery module ---------
  (check "deliver/resolved-mount-rendered"
    (lib.hasInfix "lxc.mount.entry = /example/media media none rbind,create=dir 0 0" (
      configText cfg-deliver-resolved "example-container"
    ))
    "text: ${configText cfg-deliver-resolved "example-container"}"
  )

  # --- deliver: unknown category fails the build WHEN nixstorage IS declared ------
  (check "deliver/unknown-category-fails-when-nixstorage-declared"
    (buildFails [
      baseHost
      deliveryModule
      {
        nixstorage.delivery.categories.media = {
          source = "/example/media";
          home = "media";
          mount = "zfs";
        };
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          deliver = [ "not-a-real-category" ];
        };
      }
    ])
    "expected an unresolved deliver name to fail evaluation once nixstorage.delivery.categories is declared, but it succeeded"
  )

  # --- deliver: SILENT when nixstorage is not declared at all ---------------------
  # THE assertion this whole redesign exists to prove correct: a defensive read
  # resolves to `{ }` whether nixstorage is absent, or present-but-empty -- so
  # without gating on `options ? nixstorage`, EVERY host that has not yet adopted
  # nixstorage, with ANY container declaring `deliver`, would fail evaluation. It
  # must not.
  (check "deliver/silent-when-nixstorage-entirely-absent"
    (
      !(buildFails [
        baseHost
        {
          nixlxc.containers.example-container = {
            rootfs.path = "/var/lib/nixlxc/roots/example";
            deliver = [ "media" ];
          };
        }
      ])
    )
    "a deliver entry referencing a category must never fail the build when nixstorage.delivery is not declared at all -- it must resolve to nothing, silently"
  )

  (check "deliver/no-mount-rendered-when-nixstorage-entirely-absent" (
    !(lib.hasInfix "lxc.mount.entry" (configText cfg-deliver-nixstorage-absent "example-container"))
  ) "text: ${configText cfg-deliver-nixstorage-absent "example-container"}")

]
