# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-clxc.nix — `clxc` guard/materialize wiring through the modules.
#
# A fake zero-dependency `clxc` package stands in for the real binary: the
# checks prove the wiring (hook path, marker rendering, apply script), never
# the binary itself, and need no network or unreleased artefact.
{
  pkgs,
  lib,
  check,
  evalNixos,
  buildFails,
  failsWith,
  configText,
  baseHost,
  externalRuntimeHost,
}:
let
  fakeClxc = pkgs.writeShellScriptBin "clxc" "";
  # Strip store-path context before embedding in a `hasInfix` needle: lib.hasInfix
  # is implemented via `builtins.match`, which refuses a regex carrying context.
  clean = builtins.unsafeDiscardStringContext;
  clxcExe = clean (lib.getExe' fakeClxc "clxc");

  clxcHost = {
    nixlxc.host = {
      enable = true;
      containersPath = "/var/lib/nixlxc/containers";
      clxcPackage = fakeClxc;
    };
  };

  cfg-clxc-positive = evalNixos [
    clxcHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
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
      };
    }
  ];

  cfg-clxc-no-dynamic = evalNixos [
    clxcHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
      };
    }
  ];

  cfg-clxc-external = evalNixos [
    externalRuntimeHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        devices = {
          denyAll = true;
          dynamic = [
            {
              path = "/dev/kfd";
              perms = "rwm";
            }
          ];
        };
      };
    }
    {
      nixlxc.host.materialisedBy = "external-unit";
    }
  ];
in
[
  # ── Positive: dynamic device + guard, managed runtime ──────────────────────
  (check "clxc/dynamic-device-and-guard-render-and-materialize"
    (
      let
        t = configText cfg-clxc-positive "example-container";
        parts = lib.splitString "lxc.cgroup2.devices.deny = a" t;
        script = cfg-clxc-positive.systemd.services."nixlxc-container-example-container-apply".script;
      in
      lib.length parts == 2
      && lib.hasInfix "# nixlxc.dynamic-device = /dev/kfd rwm" (lib.elemAt parts 1)
      && lib.hasInfix "lxc.hook.pre-start = ${clxcExe}" t
      && lib.hasInfix "${clxcExe} materialize" script
      && lib.hasInfix "/etc/nixlxc/containers/example-container.config" script
      && lib.hasInfix "/var/lib/nixlxc/containers/example-container/config" script
    )
    "text: ${clean (configText cfg-clxc-positive "example-container")} script: ${
      clean cfg-clxc-positive.systemd.services."nixlxc-container-example-container-apply".script
    }"
  )

  (check "clxc/dynamic-guard-evaluates-cleanly" (
    !(buildFails [
      clxcHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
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
        };
      }
    ])
  ) "a fully specified clxc container must evaluate cleanly")

  # ── Positive: no dynamic devices keeps the plain install path ─────────────
  (check "clxc/no-dynamic-devices-keeps-install"
    (
      let
        script = cfg-clxc-no-dynamic.systemd.services."nixlxc-container-example-container-apply".script;
      in
      lib.hasInfix "install -Dm0644" script && !(lib.hasInfix "materialize" script)
    )
    "script: ${
      clean cfg-clxc-no-dynamic.systemd.services."nixlxc-container-example-container-apply".script
    }"
  )

  # ── Positive: external runtime owns materialisation, clxcPackage may be null
  (check "clxc/external-runtime-dynamic-without-package-renders-marker" (
    let
      t = configText cfg-clxc-external "example-container";
    in
    lib.hasInfix "# nixlxc.dynamic-device = /dev/kfd rwm" t
    && lib.hasInfix "lxc.cgroup2.devices.deny = a" t
  ) "text: ${clean (configText cfg-clxc-external "example-container")}")

  (check "clxc/external-runtime-dynamic-without-package-evaluates"
    (
      !(buildFails [
        externalRuntimeHost
        {
          nixlxc.host.materialisedBy = "external-unit";
          nixlxc.containers.example-container = {
            rootfs.path = "/var/lib/nixlxc/roots/example";
            devices = {
              denyAll = true;
              dynamic = [
                {
                  path = "/dev/kfd";
                  perms = "rwm";
                }
              ];
            };
          };
        }
      ])
    )
    "under runtimeManagedElsewhere the external owner materialises, so clxcPackage = null must not refuse"
  )

  # ── Negative: one failsWith per assertion 1-7 ───────────────────────────────
  (check "clxc/guard-and-prestart-conflict-is-refused" (failsWith
    "both hooks.useClxcGuard and hooks.preStart are set"
    [
      clxcHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          hooks = {
            useClxcGuard = true;
            preStart = "/example/guard.sh";
          };
        };
      }
    ]
  ) "setting both a bespoke preStart and the clxc guard is ambiguous"

  )

  (check "clxc/guard-without-package-is-refused" (failsWith
    "hooks.useClxcGuard requires nixlxc.host.clxcPackage"
    [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          hooks.useClxcGuard = true;
        };
      }
    ]
  ) "the guard hook has no binary to run without clxcPackage")

  (check "clxc/dynamic-without-deny-all-is-refused" (failsWith
    "devices.dynamic requires devices.denyAll = true"
    [
      clxcHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          devices = {
            denyAll = false;
            dynamic = [
              {
                path = "/dev/kfd";
                perms = "rwm";
              }
            ];
          };
        };
      }
    ]
  ) "a dynamic marker without deny-all is decoration, like an allow without deny")

  (check "clxc/dynamic-path-outside-dev-is-refused" (failsWith
    "devices.dynamic path must start with /dev/"
    [
      clxcHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          devices = {
            denyAll = true;
            dynamic = [
              {
                path = "/var/kfd";
                perms = "rwm";
              }
            ];
          };
        };
      }
    ]
  ) "only host device paths under /dev/ can be resolved at materialisation time")

  (check "clxc/dynamic-bad-perms-is-refused" (failsWith "devices.dynamic perms must match [rwm]+" [
    clxcHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        devices = {
          denyAll = true;
          dynamic = [
            {
              path = "/dev/kfd";
              perms = "x";
            }
          ];
        };
      };
    }
  ]) "cgroup2 permissions are a non-empty subset of r, w, m")

  (check "clxc/dynamic-duplicate-path-is-refused" (failsWith "duplicate devices.dynamic path" [
    clxcHost
    {
      nixlxc.containers.example-container = {
        rootfs.path = "/var/lib/nixlxc/roots/example";
        devices = {
          denyAll = true;
          dynamic = [
            {
              path = "/dev/kfd";
              perms = "rwm";
            }
            {
              path = "/dev/kfd";
              perms = "rw";
            }
          ];
        };
      };
    }
  ]) "two entries for one path cannot both resolve to one device rule")

  (check "clxc/dynamic-managed-runtime-without-package-is-refused"
    (failsWith "devices.dynamic requires nixlxc.host.clxcPackage when nixlxc manages the runtime" [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          devices = {
            denyAll = true;
            dynamic = [
              {
                path = "/dev/kfd";
                perms = "rwm";
              }
            ];
          };
        };
      }
    ])
    "when this repo materialises the config it needs clxc materialize; without a package there is nothing to run"
  )
]
