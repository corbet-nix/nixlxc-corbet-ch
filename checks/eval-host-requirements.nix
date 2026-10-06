# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-host-requirements.nix — host-only projection and the host/container requirement refusals.
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  buildFails,
  cfg-host-only,
}:
[
  (check "host-only/lxc-enabled" cfg-host-only.virtualisation.lxc.enable
    "got: ${builtins.toJSON cfg-host-only.virtualisation.lxc.enable}"
  )

  (check "host-only/lxcpath-in-systemConfig"
    (lib.hasInfix "lxc.lxcpath = /var/lib/nixlxc/containers" cfg-host-only.virtualisation.lxc.systemConfig)
    "systemConfig: ${cfg-host-only.virtualisation.lxc.systemConfig}"
  )

  (check "host-only/lxc-service-wanted-by-multi-user"
    (lib.elem "multi-user.target" cfg-host-only.systemd.services.lxc.wantedBy)
    "wantedBy: ${builtins.toJSON cfg-host-only.systemd.services.lxc.wantedBy}"
  )

  (check "host-only/no-container-apply-services" (
    !(lib.any (n: lib.hasPrefix "nixlxc-container-" n) (lib.attrNames cfg-host-only.systemd.services))
  ) "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-host-only.systemd.services)}")

  # --- containersPath-required (failing direction) ------------------------------
  (check "containersPath-required/fails-when-unset" (buildFails [
    { nixlxc.host.enable = true; }
  ]) "expected nixlxc.host.enable with no containersPath set to fail evaluation, but it succeeded")

  # --- containers-need-a-host (failing direction) --------------------------------
  (check "containers-need-a-host/fails-when-host-disabled"
    (buildFails [
      {
        nixlxc.host.containersPath = "/var/lib/nixlxc/containers";
        nixlxc.containers.orphan = {
          rootfs.path = "/var/lib/nixlxc/roots/orphan";
        };
      }
    ])
    "expected a container defined with nixlxc.host.enable = false (its own default) to fail evaluation, but it succeeded"
  )

]
