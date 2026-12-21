# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-service.nix — host autostart toggle, trusted bridges, and system package wiring.
{
  pkgs,
  lib,
  check,
  evalNixos,
  buildFails,
  failsWith,
  baseHost,
  externalRuntimeHost,
}:
let
  # Strip store-path context before embedding store paths in strings/details.
  clean = builtins.unsafeDiscardStringContext;

  cfg-no-autostart = evalNixos [
    baseHost
    { nixlxc.host.enableAutostart = false; }
  ];

  cfg-trusted-bridge = evalNixos [
    baseHost
    { nixlxc.host.trustedBridges = [ "example-br0" ]; }
  ];

  cfg-base = evalNixos [ baseHost ];
in
[
  (check "service/enable-autostart-false-omits-lxc-service"
    (
      cfg-no-autostart.virtualisation.lxc.enable
      && lib.hasInfix "lxc.lxcpath = /var/lib/nixlxc/containers" cfg-no-autostart.virtualisation.lxc.systemConfig
      && lib.elem cfg-no-autostart.virtualisation.lxc.package cfg-no-autostart.environment.systemPackages
      && !(cfg-no-autostart.systemd.services ? lxc)
    )
    (
      "expected lxc enabled, lxcpath set, lxc package installed, and no systemd.services.lxc; got enable="
      + builtins.toJSON cfg-no-autostart.virtualisation.lxc.enable
      + ", systemConfig="
      + builtins.toJSON cfg-no-autostart.virtualisation.lxc.systemConfig
      + ", pkgInSystemPackages="
      + builtins.toJSON (
        lib.elem cfg-no-autostart.virtualisation.lxc.package cfg-no-autostart.environment.systemPackages
      )
      + ", hasLxcService="
      + builtins.toJSON (cfg-no-autostart.systemd.services ? lxc)
      + ", pkg="
      + clean (toString cfg-no-autostart.virtualisation.lxc.package)
    )
  )

  (check "service/trusted-bridges-added-to-firewall"
    (lib.elem "example-br0" cfg-trusted-bridge.networking.firewall.trustedInterfaces)
    "trustedInterfaces: ${builtins.toJSON cfg-trusted-bridge.networking.firewall.trustedInterfaces}"
  )

  (check "service/host-installs-lxc-in-system-packages"
    (lib.elem cfg-base.virtualisation.lxc.package cfg-base.environment.systemPackages)
    "expected ${clean (toString cfg-base.virtualisation.lxc.package)} in environment.systemPackages"
  )

  (check "service/trusted-bridges-with-external-runtime-is-refused"
    (failsWith
      "nixlxc.host.trustedBridges cannot be set when nixlxc.host.runtimeManagedElsewhere is true"
      [
        externalRuntimeHost
        { nixlxc.host.trustedBridges = [ "example-br0" ]; }
      ]
    )
    "under runtimeManagedElsewhere this module installs and configures nothing, so trustedBridges must be refused"
  )
]
