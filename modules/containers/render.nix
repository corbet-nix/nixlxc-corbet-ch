# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/render.nix
#
# Part of modules/containers (imported by ./default.nix): turning resolved data into the
# liblxc `.config` document -- the eval-safety rootfs fallback, the containers-path fallback,
# and `renderedConfigFor`, which threads every resolved piece into `lib.mkContainerConfig`.
# Moved here verbatim. Materialising the rendered text (environment.etc + the apply oneshot)
# stays in ./default.nix's own `config` assembly.

{
  lib,
  config,
  cfg,
  lxcConfigLib,
  resolvedMountsFor,
  resolvedIdmapFor,
  effectiveMemoryMiB,
  effectiveCpuCores,
  effectiveContainersPath,
}:

let
  effectiveHooksFor =
    name:
    let
      h = cfg.${name}.hooks;
    in
    {
      preStart =
        if h.useClxcGuard then
          if config.nixlxc.host.clxcPackage != null then
            lib.getExe' config.nixlxc.host.clxcPackage "clxc"
          else
            "/unset-clxc-package"
        else
          h.preStart;
    };

  # ── EVAL SAFETY, same discipline as nixvm's own modules/guests: `rootfs.path` has NO safe
  # default (see its own option doc), which means its
  # value can legitimately be `null` while NixOS is still forcing `config` on the way to
  # `system.build.toplevel` -- independent of, and possibly before, whichever order
  # `assertions` happens to be checked in. Indexing either directly would raise a raw,
  # unhelpful Nix type error instead of this module's own friendly, container-named assertion
  # in ./default.nix. Neither fallback is ever seen by a real user, because `assertions` is
  # what actually stops the build.
  effectiveRootfsPath =
    name: if cfg.${name}.rootfs.path != null then cfg.${name}.rootfs.path else "/unset-rootfs-path";

  renderedConfigFor =
    name:
    lxcConfigLib.mkContainerConfig {
      inherit name;
      rootfsPath = effectiveRootfsPath name;
      initCmd = cfg.${name}.initCmd;
      mounts = resolvedMountsFor name;
      idmap = resolvedIdmapFor name;
      limits = {
        memoryMiB = effectiveMemoryMiB name;
        cpuCores = effectiveCpuCores name;
      };
      autostart = cfg.${name}.autostart;
      extraConfig = cfg.${name}.extraConfig;

      # The hardware half. Each of these renders nothing when left at its default, so a container
      # that declares none of them is byte-for-byte what this module produced before they existed.
      arch = cfg.${name}.arch;
      network = cfg.${name}.network;
      capsDrop = cfg.${name}.capabilities.drop;
      autodev = cfg.${name}.autodev;
      hooks = effectiveHooksFor name;
      devices = cfg.${name}.devices;
      entries = cfg.${name}.mounts;

      # Confinement. `mountAuto` is the one value here whose default CHANGES what this module used
      # to emit -- it was a hardcode in the renderer, and the hardcoded value was the permissive one.
      mountAuto = cfg.${name}.mountAuto;
      seccompProfile = cfg.${name}.seccompProfile;
      apparmorProfile = cfg.${name}.apparmorProfile;
    };
in
{
  inherit
    renderedConfigFor
    effectiveRootfsPath
    effectiveContainersPath
    effectiveHooksFor
    ;
}
