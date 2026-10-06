# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-host-external.nix — host composition and the external-runtime carve-out (both directions).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  evalNixos,
  buildFails,
  failsWith,
  configText,
  cfg-host-only,
  cfg-external-runtime,
  cfg-one-container,
}:
[
  # --- host-only composes -------------------------------------------------------
  (check "host-only/toplevel-evaluates"
    (builtins.tryEval (
      builtins.seq (builtins.unsafeDiscardStringContext cfg-host-only.system.build.toplevel.drvPath) true
    )).success
    "expected a host with nixlxc.host.enable + containersPath set to evaluate cleanly"
  )

  # ── A runtime this module does NOT own ─────────────────────────────────────────
  # The interesting half is what it does NOT install: a host that already runs liblxc
  # under another owner must get rendering and materialisation and nothing else, or the
  # two owners fight over virtualisation.lxc and the winner is decided by merge order.
  (check "external-runtime/container-renders-without-this-module-owning-the-host"
    (lib.hasInfix "lxc.rootfs.path = dir:/var/lib/nixlxc/roots/example" (
      configText cfg-external-runtime "example-container"
    ))
    "the container must still be rendered when the runtime belongs to somebody else"
  )

  # ALL FOUR attributes the `enable` branch sets, not the two that were easiest to reach.
  # A check that covers half of what it is named for lets the other half regress silently:
  # `systemConfig` writes an lxcpath into /etc/lxc/default.conf and `systemd.packages` pulls
  # in the unit file pkgs.lxc ships. NOT `systemd.packages == [ ]` -- base NixOS puts six
  # packages there before this module is even composed, and asserting emptiness tests the
  # baseline rather than the carve-out (it failed exactly that way when first written). The
  # question is whether THIS module's lxc package is among them; either leak would mean
  # this module is quietly co-owning a runtime it has declared belongs to somebody else --
  # exactly the two-owners state the enable/runtimeManagedElsewhere assertion refuses.
  (check "external-runtime/installs-no-liblxc-runtime-of-its-own"
    (
      !cfg-external-runtime.virtualisation.lxc.enable
      && !(cfg-external-runtime.systemd.services ? lxc)
      && cfg-external-runtime.virtualisation.lxc.systemConfig == ""
      && !(lib.elem cfg-external-runtime.virtualisation.lxc.package cfg-external-runtime.systemd.packages)
    )
    (
      "declaring the runtime external must install NOTHING: got lxc.enable="
      + builtins.toJSON cfg-external-runtime.virtualisation.lxc.enable
      + ", systemConfig="
      + builtins.toJSON cfg-external-runtime.virtualisation.lxc.systemConfig
      + ", lxc package in systemd.packages="
      + builtins.toJSON (
        lib.elem cfg-external-runtime.virtualisation.lxc.package cfg-external-runtime.systemd.packages
      )
    )
  )

  # THIS ASSERTED THE OPPOSITE UNTIL 2026-08-19, and the assumption behind it was wrong.
  # Materialising needs an ordering edge -- after the storage holding containersPath, before
  # whatever starts the container -- and under an external runtime this module knows neither.
  # Its guess produced a dangling wants-link on a unit that did not exist, an install ordered
  # only after local-fs.target (1.6s) onto a pool that mounted at 227s, and a rewrite of the
  # live file AFTER the container had started from it. Render, and stop.
  # A warning nobody has watched fire is a comment. Render-only is the one thing a consumer
  # can get silently wrong -- a container that starts from whatever file is there and never
  # picks up a change -- so the warning that says so is pinned in BOTH directions.
  (check "external-runtime/warns-that-the-owner-must-materialise"
    (
      let
        w = cfg-external-runtime.warnings;
      in
      lib.length w == 1
      && lib.hasInfix "does NOT install it" (lib.head w)
      && lib.hasInfix "example-container" (lib.head w)
    )
    "warnings: ${builtins.toJSON cfg-external-runtime.warnings} -- expected exactly one, naming the container and saying this module does not install the config"
  )

  (check "external-runtime/naming-what-materialises-answers-the-warning"
    (
      (evalNixos [
        {
          nixlxc.host = {
            runtimeManagedElsewhere = true;
            containersPath = "/var/lib/nixlxc/containers";
            materialisedBy = "example-start.service ExecStartPre";
          };
        }
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
      ]).warnings == [ ]
    )
    "naming the mechanism must answer the question, not merely mute it -- and must not leave the warning firing forever at a consumer doing it right"
  )

  (check "external-runtime/the-ordinary-path-is-NOT-warned-at" (cfg-one-container.warnings == [ ])
    "warnings: ${builtins.toJSON cfg-one-container.warnings} -- when this module owns the runtime it materialises, so warning would be noise"
  )

  (check "external-runtime/does-NOT-materialise-because-it-cannot-order-that-correctly" (
    !(cfg-external-runtime.systemd.services ? "nixlxc-container-example-container-apply")
  ) "under an external runtime the owner materialises; this module cannot know what to order against")

  (check "external-runtime/but-the-rendered-config-is-still-published-for-the-owner-to-read" (
    cfg-external-runtime.environment.etc ? "nixlxc/containers/example-container.config"
  ) "render-only still has to PUBLISH, or the owner has nothing to install from")

  # And when the runtime IS ours, the oneshot must still exist -- otherwise this change would
  # have quietly removed materialisation for every ordinary consumer.
  (check "external-runtime/the-oneshot-still-exists-when-this-module-owns-the-runtime" (
    cfg-one-container.systemd.services ? "nixlxc-container-example-container-apply"
  ) "the ordinary path must be untouched by the external-runtime carve-out")

  # The original refusal still stands for the case it was written for.
  (check "external-runtime/a-container-with-no-host-at-all-is-still-refused" (buildFails [
    { nixlxc.host.containersPath = "/var/lib/nixlxc/containers"; }
    { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
  ]) "neither enable nor runtimeManagedElsewhere: the rendered config could never be started")

  (check "external-runtime/claiming-both-owners-is-refused" (failsWith "two owners of one runtime" [
    {
      nixlxc.host = {
        enable = true;
        runtimeManagedElsewhere = true;
        containersPath = "/var/lib/nixlxc/containers";
      };
    }
  ]) "they are alternatives; both set means which runtime is authoritative is decided by merge order")

  (check "external-runtime/containersPath-is-still-required" (failsWith
    "nixlxc.host.containersPath must be set"
    [
      { nixlxc.host.runtimeManagedElsewhere = true; }
      { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
    ]
  ) "the renderer has to know where the other owner keeps its containers")

]
