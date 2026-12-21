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

  fakeClxc = pkgs.writeShellScriptBin "clxc" "";
  clxcExe = clean (lib.getExe' fakeClxc "clxc");

  cfg-managed = evalNixos [
    baseHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        service = {
          enable = true;
          wantedBy = [ "example-storage.target" ];
          after = [ "example-storage.target" ];
          requires = [ "example-storage.target" ];
        };
      };
    }
  ];

  cfg-managed-dynamic = evalNixos [
    baseHost
    { nixlxc.host.enableAutostart = false; }
    { nixlxc.host.clxcPackage = fakeClxc; }
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        autostart = true;
        devices = {
          denyAll = true;
          dynamic = [
            {
              path = "/dev/kfd";
              perms = "rwm";
            }
          ];
        };
        hooks.useClxcGuard = true;
        service = {
          enable = true;
          wantedBy = [ "example-storage.target" ];
          after = [ "example-storage.target" ];
          requires = [ "example-storage.target" ];
          extraExecStartPre = [ "/example/extra-pre" ];
        };
      };
    }
  ];

  cfg-apply-no-autostart = evalNixos [
    baseHost
    { nixlxc.host.enableAutostart = false; }
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
      };
    }
  ];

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

  (check "service/managed-unit-replaces-apply-service" (
    cfg-managed.systemd.services ? "lxc-example-container"
    && !(cfg-managed.systemd.services ? "nixlxc-container-example-container-apply")
  ) "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-managed.systemd.services)}")

  (check "service/managed-unit-shape-and-lifecycle" (
    let
      u = cfg-managed.systemd.services."lxc-example-container";
    in
    u.serviceConfig.Type == "forking"
    && u.serviceConfig.RemainAfterExit == true
    && u.restartIfChanged == false
    && u.wantedBy == [ "example-storage.target" ]
    && u.after == [ "example-storage.target" ]
    && u.requires == [ "example-storage.target" ]
    && lib.hasInfix "lxc-start -n example-container" (clean u.serviceConfig.ExecStart)
    && lib.hasInfix "lxc-wait" (clean u.serviceConfig.ExecStartPost)
    && lib.hasInfix "-s RUNNING -t 120" (clean u.serviceConfig.ExecStartPost)
    && lib.hasInfix "--timeout 60" (clean u.serviceConfig.ExecStop)
    && lib.hasInfix " -k" (clean u.serviceConfig.ExecStop)
    && u.serviceConfig.TimeoutStartSec == 360
    && u.serviceConfig.TimeoutStopSec == "150s"
    && lib.hasInfix "install -Dm0644" (clean (lib.elemAt u.serviceConfig.ExecStartPre 0))
    && !(buildFails [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          service = {
            enable = true;
            wantedBy = [ "example-storage.target" ];
            after = [ "example-storage.target" ];
            requires = [ "example-storage.target" ];
          };
        };
      }
    ])
  ) "managed unit: ${builtins.toJSON cfg-managed.systemd.services."lxc-example-container"}")

  (check "service/managed-unit-with-dynamic-devices-uses-clxc-materialize"
    (
      let
        u = cfg-managed-dynamic.systemd.services."lxc-example-container";
        pre = u.serviceConfig.ExecStartPre;
      in
      lib.length pre == 2
      &&
        clean (lib.elemAt pre 0)
        == "${clxcExe} materialize /etc/nixlxc/containers/example-container.config /var/lib/nixlxc/containers/example-container/config"
      && lib.elemAt pre 1 == "/example/extra-pre"
    )
    "ExecStartPre: ${
      builtins.toJSON
        cfg-managed-dynamic.systemd.services."lxc-example-container".serviceConfig.ExecStartPre
    }"
  )

  (check "service/apply-service-drops-lxc-wants-when-autostart-disabled"
    (
      let
        u = cfg-apply-no-autostart.systemd.services."nixlxc-container-example-container-apply";
      in
      u.wantedBy == [ "multi-user.target" ] && u.before == [ ]
    )
    "wantedBy: ${
      builtins.toJSON
        cfg-apply-no-autostart.systemd.services."nixlxc-container-example-container-apply".wantedBy
    } before: ${
      builtins.toJSON
        cfg-apply-no-autostart.systemd.services."nixlxc-container-example-container-apply".before
    }"
  )

  (check "service/service-with-external-runtime-is-refused" (failsWith
    "service.enable cannot be used with nixlxc.host.runtimeManagedElsewhere"
    [
      externalRuntimeHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          service.enable = true;
        };
      }
    ]
  ) "an external runtime owner starts containers itself, so no lifecycle unit may be emitted")

  (check "service/autostart-conflict-with-host-autostart-is-refused" (failsWith
    "service.enable with autostart = true conflicts with nixlxc.host.enableAutostart"
    [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          autostart = true;
          service.enable = true;
        };
      }
    ]
  ) "one boot path per container: lxc.service autostart or the per-container unit")

  (check "service/invalid-container-name-for-service-is-refused" (failsWith
    "invalid name for service.enable"
    [
      baseHost
      {
        nixlxc.containers."bad name" = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          service.enable = true;
        };
      }
    ]
  ) "a space in the container name cannot render a systemd unit name")
]
