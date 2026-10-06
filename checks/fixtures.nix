# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/fixtures.nix — shared evaluators, plain helpers, and fixtures.
#
# Single source for every evaluator and evaluated config the property groups
# read. Extracted verbatim from checks/default.nix (pre-split 1488 lines);
# no fixture, assertion, or module composition changed here.
#
# Positive cases compose the REAL sibling modules (`deliveryModule`,
# `posixModule`, `nixhostModule`, `disksModule` — the foreman-added
# checks-only flake inputs); the renamed-shape decoys in ./stub-modules.nix
# exist ONLY for the fact-wiring negative (state (c)) meta-tests. Groups
# receive what they need as explicit plain function arguments, never
# `_module.args`, and define no fixture of their own.
{
  lib,
  system,
  lxcHostModule,
  containersModule,
  deliveryModule,
  posixModule,
  nixhostModule,
  disksModule,
}:
let
  lxcConfigLib = import ../lib/lxc-config.nix { inherit lib; };
  # Renamed-shape decoys only (see stub-modules.nix's header): every positive case below
  # composes the REAL sibling modules passed in above.
  stubs = import ./stub-modules.nix { inherit lib; };

  check = name: ok: detail: { inherit name ok detail; };

  # ── Stubs every fixture below needs to reach system.build.toplevel ──────────────────
  bootStub = {
    fileSystems."/" = {
      device = "nodev";
      fsType = "tmpfs";
    };
    boot.loader.grub = {
      enable = true;
      devices = [ "nodev" ];
    };
    networking.hostName = "example-lxc-host";
    system.stateVersion = "25.05";
  };

  evalNixos =
    extraModules:
    (lib.nixosSystem {
      inherit system;
      modules = [
        lxcHostModule
        containersModule
        bootStub
      ]
      ++ extraModules;
    }).config;

  # Mirrors nixvm's own `buildFails`: forcing `system.build.toplevel` is what actually runs
  # `assertions` (a bare read of `.config.assertions` is a passive list nobody enforced yet).
  # `seq` reaches the wrapping throw without deep-forcing, or building, the whole system
  # closure; the string context is discarded so this stays an EVAL check, never a build.
  buildFails =
    extraModules:
    !(builtins.tryEval (
      builtins.seq (builtins.unsafeDiscardStringContext (evalNixos extraModules).system.build.toplevel.drvPath) true
    )).success;

  # WHAT `buildFails` DOES NOT PROVE: it reports THAT evaluation failed, never why. A check named
  # for one refusal therefore stays green if an unrelated throw takes its place -- rename an option
  # a fixture sets and every refusal check "passes" while testing nothing. That is fine for the
  # structural cases below (where the fixture is one line and the failure has one candidate cause)
  # and not fine for a refusal this module states in its own words, because the message IS the
  # feature. `failsWith` reads the assertion list instead of forcing a derivation, so it can match
  # the text a reader would actually be shown; a fixture that fails for some other reason makes the
  # whole `assertions` read throw, `tryEval` catches it, and the check goes RED rather than green.
  failsWith =
    infix: extraModules:
    let
      r = builtins.tryEval (
        lib.any (a: !a.assertion && lib.hasInfix infix a.message) (evalNixos extraModules).assertions
      );
    in
    r.success && r.value;

  baseHost = {
    nixlxc.host = {
      enable = true;
      containersPath = "/var/lib/nixlxc/containers";
    };
  };

  # ── Fixtures ─────────────────────────────────────────────────────────────────────
  cfg-host-only = evalNixos [ baseHost ];

  # The real nixhost module asserts its own namespace root (`nixhost.name`) whenever
  # assertions are forced, so every fixture below that composes `nixhostModule` AND forces
  # `system.build.toplevel` (via `buildFails`/`failsWith`) states it. Fixtures that only read
  # rendered text or warnings never force those assertions and need nothing extra.
  nixhostName = {
    nixhost.name = "example-lxc-host";
  };

  # A host whose liblxc runtime belongs to somebody else -- a bespoke module, a foreign-distro
  # plane, an inherited setup. nixlxc renders and materialises the container; it installs nothing.
  externalRuntimeHost = {
    nixlxc.host = {
      runtimeManagedElsewhere = true;
      containersPath = "/var/lib/nixlxc/containers";
    };
  };

  cfg-external-runtime = evalNixos [
    externalRuntimeHost
    { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
  ];

  cfg-one-container = evalNixos [
    baseHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
      };
    }
  ];

  # ── THE HARDWARE HALF, WIRED THROUGH THE MODULE ────────────────────────────────────────
  # Every option below is one this module hands to lib/lxc-config.nix in `renderedConfigFor`.
  # Until this fixture existed, NO eval fixture declared any of them: the config-render/* group
  # calls the renderer directly and never sees the wiring, so severing a single line of it --
  # `entries = cfg.<name>.mounts` -> `entries = [ ]` -- rendered a container with ZERO mount
  # entries (no /home, no shared /nix, no device nodes) and all 73 checks stayed green.
  #
  # That is this repo's own study finding #6 one layer up: a check that cannot fail on the
  # mutation it is named for. The assertions below are written against the RENDERED TEXT of a
  # container declared through the options, so cutting any wire fails by name.
  cfg-hardware = evalNixos [
    baseHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        arch = "linux32";
        autodev = true;
        hooks.preStart = "/example/guard.sh";
        capabilities.drop = [
          "sys_module"
          "sys_boot"
        ];
        network = [
          {
            type = "veth";
            link = "example-br0";
            up = true;
            name = "eth0";
            hwaddr = "00:16:3e:00:00:01";
          }
          {
            type = "veth";
            link = "example-br1";
            up = false;
            name = "eth1";
            hwaddr = null;
          }
        ];
        devices = {
          denyAll = true;
          allow = [
            "c *:* m"
            "c 1:3 rwm"
            "c 226:0 rwm"
          ];
        };
        mounts = [
          {
            source = "/dev/example-node";
            target = "/dev/example-node";
            fsType = "none";
            options = [
              "bind"
              "create=file"
            ];
          }
          {
            source = "tmpfs";
            target = "sys/example";
            fsType = "tmpfs";
            options = [
              "ro"
              "size=4k"
              "create=dir"
            ];
          }
        ];
      };
    }
  ];

  cfg-container-autostart = evalNixos [
    baseHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        autostart = true;
      };
    }
  ];

  # deliver, resolved for real against nixstorage's own delivery module -------------------
  cfg-deliver-resolved = evalNixos [
    baseHost
    deliveryModule
    {
      nixstorage.delivery.categories.media = {
        source = "/example/media";
        home = "media";
        # Mandatory in the real module; the renderer only reads source/home.
        mount = "zfs";
      };
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        deliver = [ "media" ];
      };
    }
  ];

  # deliver, nixstorage entirely ABSENT (no stub imported at all) -- must stay silent -------
  cfg-deliver-nixstorage-absent = evalNixos [
    baseHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        deliver = [ "media" ];
      };
    }
  ];

  # idmap, resolved for real against nixiam's own posix module --------------------------
  # (nixiam's range/collision assertions live under `mkIf enable`, which no fixture sets,
  # so the invented fixture numbers below type-check without tripping registry policy.)
  cfg-idmap-resolved = evalNixos [
    baseHost
    posixModule
    {
      nixiam.posix.identities.container-base = {
        uid = 100000;
      };
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        idmap.base = "container-base";
      };
    }
  ];

  # ── uid != gid, which is the only shape that can see a u/g swap ────────────────────────
  # Every other idmap fixture here resolves an identity whose `gid` is unset -- a User Private
  # Group, numerically equal to the uid -- so `lxc.idmap = u ...` and `= g ...` carry the SAME
  # number and swapping the two arguments in the renderer changes nothing observable. That is
  # precisely the failure this repo says must never pass quietly: a container silently more
  # privileged, or differently privileged, than declared.
  cfg-idmap-split = evalNixos [
    baseHost
    posixModule
    {
      nixiam.posix.identities.example-split = {
        uid = 100000;
        gid = 200000;
      };
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        idmap.base = "example-split";
      };
    }
  ];

  configText = cfg: name: cfg.environment.etc."nixlxc/containers/${name}.config".text;

  # ── fact-wiring fixtures: `lib.probeFact` proven THROUGH the real `modules/containers` ──────
  #
  # A container that references NOTHING from any of the three siblings (no `deliver`, no
  # `idmap.base`) -- so the only thing that could possibly produce a warning or an assertion is
  # the probe itself, never a value-consuming check reacting to an unresolved name.
  quietContainer = {
    nixlxc.containers.example-container = {
      rootfs.path = "/var/lib/nixlxc/roots/example";
    };
  };

  # All three siblings composed with their REAL modules (the same ones the tests above
  # already use) -- must produce zero warnings. `disksModule` rides along because the real
  # nixhost module mirrors `nixstorage.disks` into its own level-1 table: a delivery-only
  # composition would leave that mirror -- correctly, by its own contract -- warning.
  cfg-facts-all-faithful = evalNixos [
    baseHost
    deliveryModule
    disksModule
    posixModule
    nixhostModule
    quietContainer
  ];

  # None of the three siblings composed at all -- state (a), must also produce zero warnings.
  cfg-facts-none-composed = evalNixos [
    baseHost
    quietContainer
  ];

  # Each sibling composed under its RENAMED decoy shape -- state (c) -- one at a time, so each
  # check attributes its one warning to the right probe.
  cfg-facts-nixstorage-renamed = evalNixos [
    baseHost
    stubs.nixstorageDeliveryRenamedStub
    quietContainer
  ];

  cfg-facts-nixiam-renamed = evalNixos [
    baseHost
    stubs.nixiamPosixRenamedStub
    quietContainer
  ];

  cfg-facts-nixhost-renamed = evalNixos [
    baseHost
    stubs.nixhostEnvironmentsRenamedStub
    quietContainer
  ];
in
{
  inherit
    lxcConfigLib
    stubs
    check
    evalNixos
    buildFails
    failsWith
    baseHost
    cfg-host-only
    nixhostName
    externalRuntimeHost
    cfg-external-runtime
    cfg-one-container
    cfg-hardware
    cfg-container-autostart
    cfg-deliver-resolved
    cfg-deliver-nixstorage-absent
    cfg-idmap-resolved
    cfg-idmap-split
    configText
    quietContainer
    cfg-facts-all-faithful
    cfg-facts-none-composed
    cfg-facts-nixstorage-renamed
    cfg-facts-nixiam-renamed
    cfg-facts-nixhost-renamed
    ;
}
