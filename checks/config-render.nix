# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/config-render.nix — pure config-render unit tests (no nixosSystem).
#
# Extracted verbatim from checks/default.nix (26 checks, same order, plus the
# `TWO CHECKS REMOVED` record comment). `lxcConfigLib` arrives as an explicit
# plain argument; `baseArgs`/`render`/`renderThrows` are defined once here.
{
  lib,
  check,
  lxcConfigLib,
}:
let
  baseArgs = {
    name = "unit-test-container";
    rootfsPath = "/example/rootfs";
    initCmd = "/sbin/init";
    mounts = [ ];
    idmap = null;
    limits = {
      memoryMiB = null;
      cpuCores = 2;
    };
    autostart = false;
    extraConfig = "";
  };

  render = args: lxcConfigLib.mkContainerConfig (baseArgs // args);

  # Forcing the rendered STRING is what reaches a throw raised inside an interpolation --
  # `mkContainerConfig` itself returns without evaluating its body.
  renderThrows = args: !(builtins.tryEval (builtins.seq (render args) true)).success;
in
[
  (check "config-render/rootfs-dir-mode" (lib.hasInfix "lxc.rootfs.path = dir:/example/rootfs" (
    render { }
  )) "rendered: ${render { }}")

  # ── The hardware half ─────────────────────────────────────────────────────────────
  # Everything below renders NOTHING when left alone, so a container declaring none of it
  # is byte-for-byte what this renderer produced before these existed. Each case pins the
  # part of the liblxc key a caller cannot check by reading their own declaration.

  # THE INDEX IS POSITIONAL AND NOT THE CALLER'S. A duplicated or skipped `lxc.net.<n>` is a
  # config liblxc reads differently from how it looks, so the number comes from list order.
  (check "config-render/network-interfaces-are-indexed-by-position"
    (
      let
        r = render {
          network = [
            {
              type = "veth";
              link = "br0";
              up = true;
              name = "eth0";
              hwaddr = "00:16:3e:00:00:01";
            }
            {
              type = "veth";
              link = "br1";
              up = false;
              name = "eth1";
              hwaddr = null;
            }
          ];
        };
      in
      lib.hasInfix "lxc.net.0.link = br0" r
      && lib.hasInfix "lxc.net.0.hwaddr = 00:16:3e:00:00:01" r
      && lib.hasInfix "lxc.net.1.link = br1" r
      # `up = false` prints no flags line at all, rather than a falsy one liblxc would not read
      && !(lib.hasInfix "lxc.net.1.flags" r)
    )
    "rendered: ${
      render {
        network = [
          {
            type = "veth";
            link = "br0";
            up = true;
            name = "eth0";
            hwaddr = null;
          }
        ];
      }
    }"
  )

  (check "config-render/no-network-declared-renders-no-net-keys" (
    !(lib.hasInfix "lxc.net." (render { }))
  ) "rendered: ${render { }}")

  # DENY BEFORE ALLOW, and it is the mechanism rather than tidiness: the cgroup2 filter is
  # evaluated as written, so an allowlist printed before its deny never applies.
  (check "config-render/device-deny-is-rendered-before-its-allows"
    (
      let
        r = render {
          devices = {
            denyAll = true;
            allow = [
              "c 1:3 rwm"
              "c 5:0 rwm"
            ];
          };
        };
        # Split on the deny and require BOTH allows in the tail: that is ordering stated as a
        # property of the text rather than as two line numbers compared.
        parts = lib.splitString "lxc.cgroup2.devices.deny = a" r;
        afterDeny = lib.elemAt parts 1;
      in
      lib.length parts == 2
      && lib.hasInfix "devices.allow = c 1:3 rwm" afterDeny
      && lib.hasInfix "devices.allow = c 5:0 rwm" afterDeny
    )
    "rendered: ${
      render {
        devices = {
          denyAll = true;
          allow = [ "c 1:3 rwm" ];
        };
      }
    }"
  )

  (check "config-render/allows-without-deny-render-no-deny-line"
    (
      let
        r = render {
          devices = {
            denyAll = false;
            allow = [ "c 1:3 rwm" ];
          };
        };
      in
      lib.hasInfix "devices.allow = c 1:3 rwm" r && !(lib.hasInfix "devices.deny" r)
    )
    "rendered: ${
      render {
        devices = {
          denyAll = false;
          allow = [ "c 1:3 rwm" ];
        };
      }
    }"
  )

  # liblxc's five-field entry, including the two trailing zeroes it requires.
  (check "config-render/mount-entry-shape-and-relative-target"
    (
      let
        r = render {
          entries = [
            {
              source = "/dev/net/tun";
              target = "/dev/net/tun";
              fsType = "none";
              options = [
                "bind"
                "create=file"
              ];
            }
            {
              source = "tmpfs";
              target = "sys/power";
              fsType = "tmpfs";
              options = [
                "ro"
                "size=4k"
                "create=dir"
              ];
            }
          ];
        };
      in
      # leading "/" on the target is stripped, because liblxc reads it container-relative
      lib.hasInfix "lxc.mount.entry = /dev/net/tun dev/net/tun none bind,create=file 0 0" r
      && lib.hasInfix "lxc.mount.entry = tmpfs sys/power tmpfs ro,size=4k,create=dir 0 0" r
    )
    "rendered: ${
      render {
        entries = [
          {
            source = "/dev/net/tun";
            target = "/dev/net/tun";
            fsType = "none";
            options = [ "bind" ];
          }
        ];
      }
    }"
  )

  (check "config-render/caps-autodev-hook-and-arch"
    (
      let
        r = render {
          capsDrop = [
            "sys_module"
            "sys_boot"
          ];
          autodev = true;
          hooks.preStart = "/example/guard.sh";
          arch = "linux32";
        };
      in
      lib.hasInfix "lxc.cap.drop = sys_module sys_boot" r
      && lib.hasInfix "lxc.autodev = 1" r
      && lib.hasInfix "lxc.hook.pre-start = /example/guard.sh" r
      && lib.hasInfix "lxc.arch = linux32" r
    )
    "rendered: ${
      render {
        capsDrop = [ "sys_module" ];
        autodev = true;
      }
    }"
  )

  # An explicit 0 records a DECISION not to autostart; silence records only that nobody
  # wrote a line. Both are printed so the two are never confused.
  (check "config-render/autostart-is-stated-in-both-directions" (
    lib.hasInfix "lxc.start.auto = 0" (render {
      autostart = false;
    })
    && lib.hasInfix "lxc.start.auto = 1" (render {
      autostart = true;
    })
  ) "off: ${render { autostart = false; }}")

  (check "config-render/init-cmd" (lib.hasInfix "lxc.init.cmd = /sbin/init" (
    render { }
  )) "rendered: ${render { }}")

  # ── Confinement ───────────────────────────────────────────────────────────────────
  # `lxc.mount.auto` used to be a hardcode in the renderer with no option above it, and the
  # hardcoded value was the permissive one. These pin the SAFE default and the override, in
  # that order, because the danger is a caller inheriting `rw` without ever naming it.
  (check "config-render/mount-auto-defaults-to-liblxc-upstream-mixed" (lib.hasInfix
    "lxc.mount.auto = cgroup:mixed proc:mixed sys:mixed"
    (render { })
  ) "rendered: ${render { }}")

  (check "config-render/mount-auto-renders-an-override-verbatim" (
    let
      r = render { mountAuto = "proc:rw sys:rw cgroup:rw:force"; };
    in
    lib.hasInfix "lxc.mount.auto = proc:rw sys:rw cgroup:rw:force" r && !(lib.hasInfix "cgroup:mixed" r)
  ) "rendered: ${render { mountAuto = "proc:rw sys:rw cgroup:rw:force"; }}")

  # Absence is the default and it must render NO key -- an empty `lxc.seccomp.profile =`
  # line is not the same fact as no line, and liblxc would read it as a path.
  (check "config-render/seccomp-and-apparmor-render-nothing-by-default" (
    let
      r = render { };
    in
    !(lib.hasInfix "lxc.seccomp.profile" r) && !(lib.hasInfix "lxc.apparmor.profile" r)
  ) "rendered: ${render { }}")

  (check "config-render/seccomp-and-apparmor-render-when-set"
    (
      let
        r = render {
          seccompProfile = "/etc/lxc/x.seccomp";
          apparmorProfile = "unconfined";
        };
      in
      lib.hasInfix "lxc.seccomp.profile = /etc/lxc/x.seccomp" r
      && lib.hasInfix "lxc.apparmor.profile = unconfined" r
    )
    "rendered: ${
      render {
        seccompProfile = "/etc/lxc/x.seccomp";
        apparmorProfile = "unconfined";
      }
    }"
  )

  # ── entryLine: the shapes liblxc MISPARSES rather than rejects ─────────────────────
  # An fstab line is delimited by whitespace RUNS, so a field that renders empty shifts
  # every field after it and liblxc reads a different mount than the one declared -- with
  # no error. These are refusals for that reason, not style.
  (check "config-render/entry-target-is-stripped-to-a-fixed-point"
    (
      let
        r = render {
          entries = [
            {
              source = "/dev/kfd";
              target = "//dev/kfd";
            }
          ];
        };
      in
      lib.hasInfix "lxc.mount.entry = /dev/kfd dev/kfd none bind,create=file 0 0" r
    )
    "a target liblxc still reads as absolute is one it silently skips: ${
      render {
        entries = [
          {
            source = "/dev/kfd";
            target = "//dev/kfd";
          }
        ];
      }
    }"
  )

  (check "config-render/entry-with-empty-options-is-refused" (renderThrows {
    entries = [
      {
        source = "/dev/kfd";
        target = "/dev/kfd";
        options = [ ];
      }
    ];
  }) "empty options render a double space, so liblxc reads the 0 as the fstype")

  (check "config-render/entry-targeting-the-container-root-is-refused" (renderThrows {
    entries = [
      {
        source = "tmpfs";
        target = "/";
        fsType = "tmpfs";
        options = [ "ro" ];
      }
    ];
  }) "a target that normalises to empty renders the source into the target column")

  # The `or` fallbacks a DIRECT caller gets (no module system applying option defaults)
  # must match the option surface's own, or the two callers render differently. Every other
  # fixture supplies both fields, so nothing else would notice them drifting.
  (check "config-render/entry-fallback-defaults-match-the-option-surface"
    (lib.hasInfix "lxc.mount.entry = /dev/dri dev/dri none bind,create=file 0 0" (render {
      entries = [
        {
          source = "/dev/dri";
          target = "/dev/dri";
        }
      ];
    }))
    "rendered: ${
      render {
        entries = [
          {
            source = "/dev/dri";
            target = "/dev/dri";
          }
        ];
      }
    }"
  )

  (check "config-render/idmap-lines-when-set"
    (
      let
        text = render {
          idmap = {
            hostUidBase = 100000;
            hostGidBase = 100000;
            count = 65536;
          };
        };
      in
      lib.hasInfix "lxc.idmap = u 0 100000 65536" text && lib.hasInfix "lxc.idmap = g 0 100000 65536" text
    )
    "rendered: ${
      render {
        idmap = {
          hostUidBase = 100000;
          hostGidBase = 100000;
          count = 65536;
        };
      }
    }"
  )

  (check "config-render/no-idmap-lines-when-null" (
    !(lib.hasInfix "lxc.idmap" (render {
      idmap = null;
    }))
  ) "rendered: ${render { idmap = null; }}")

  (check "config-render/memory-line-when-set"
    (lib.hasInfix "lxc.cgroup2.memory.max = 536870912" (render {
      limits = {
        memoryMiB = 512;
        cpuCores = 2;
      };
    }))
    "rendered: ${
      render {
        limits = {
          memoryMiB = 512;
          cpuCores = 2;
        };
      }
    }"
  )

  (check "config-render/no-memory-line-when-null"
    (
      !(lib.hasInfix "lxc.cgroup2.memory.max" (render {
        limits = {
          memoryMiB = null;
          cpuCores = 2;
        };
      }))
    )
    "rendered: ${
      render {
        limits = {
          memoryMiB = null;
          cpuCores = 2;
        };
      }
    }"
  )

  (check "config-render/cpu-line-scales-with-cores"
    (lib.hasInfix "lxc.cgroup2.cpu.max = 400000 100000" (render {
      limits = {
        memoryMiB = null;
        cpuCores = 4;
      };
    }))
    "rendered: ${
      render {
        limits = {
          memoryMiB = null;
          cpuCores = 4;
        };
      }
    }"
  )

  # TWO CHECKS REMOVED HERE rather than kept for the count. They asserted
  # `lxc.start.auto = 1` and `= 0` in isolation, and `autostart-is-stated-in-both-directions`
  # above already asserts BOTH conjuncts -- so neither could fail while that one passed, and
  # a suite reporting three passes for one property overstates its own coverage.
  #
  # Their reason for existing survives them and is worth keeping: printing `= 0` rather than
  # omitting the line renders the same BEHAVIOUR (0 is liblxc's own default) while recording
  # a different FACT -- silence says only that nobody wrote a line, where `lxc.start.auto = 0`
  # says somebody decided this container does not come up with the host. That argument now
  # lives once, next to `autostartLine` in lib/lxc-config.nix, instead of in three places.

  (check "config-render/mount-line-rendered-relative-and-rbind"
    (lib.hasInfix "lxc.mount.entry = /example/media media none rbind,create=dir 0 0" (render {
      mounts = [
        {
          source = "/example/media";
          target = "media";
        }
      ];
    }))
    "rendered: ${
      render {
        mounts = [
          {
            source = "/example/media";
            target = "media";
          }
        ];
      }
    }"
  )

  (check "config-render/multiple-mount-lines-all-present"
    (
      let
        text = render {
          mounts = [
            {
              source = "/example/media";
              target = "media";
            }
            {
              source = "/example/work";
              target = "work";
            }
          ];
        };
      in
      lib.hasInfix "lxc.mount.entry = /example/media media none rbind,create=dir 0 0" text
      && lib.hasInfix "lxc.mount.entry = /example/work work none rbind,create=dir 0 0" text
    )
    "rendered: ${
      render {
        mounts = [
          {
            source = "/example/media";
            target = "media";
          }
          {
            source = "/example/work";
            target = "work";
          }
        ];
      }
    }"
  )

  (check "config-render/extra-config-appended" (lib.hasInfix "lxc.cap.drop = sys_module" (render {
    extraConfig = "lxc.cap.drop = sys_module";
  })) "rendered: ${render { extraConfig = "lxc.cap.drop = sys_module"; }}")

  (check "config-render/name-interpolated" (lib.hasInfix "lxc.uts.name = unit-test-container" (
    render { }
  )) "rendered: ${render { }}")

  (check "config-render/dynamic-devices-render-after-deny-and-allows"
    (
      let
        r = render {
          devices = {
            denyAll = true;
            allow = [ "c 1:3 rwm" ];
            dynamic = [
              {
                path = "/dev/kfd";
                perms = "rwm";
              }
            ];
          };
        };
        parts = lib.splitString "lxc.cgroup2.devices.deny = a" r;
        afterDeny = lib.elemAt parts 1;
        # The marker must come AFTER the allow lines, not merely after the deny:
        # split the tail on the allow line and require the marker in its second half.
        afterAllow = lib.splitString "lxc.cgroup2.devices.allow = c 1:3 rwm" afterDeny;
      in
      lib.length parts == 2
      && lib.length afterAllow == 2
      && lib.hasInfix "# nixlxc.dynamic-device = /dev/kfd rwm" (lib.elemAt afterAllow 1)
    )
    "rendered: ${
      render {
        devices = {
          denyAll = true;
          allow = [ "c 1:3 rwm" ];
          dynamic = [
            {
              path = "/dev/kfd";
              perms = "rwm";
            }
          ];
        };
      }
    }"
  )

  (check "config-render/empty-dynamic-devices-renders-no-marker" (
    !(lib.hasInfix "# nixlxc.dynamic-device" (render { }))
    && !(lib.hasInfix "# nixlxc.dynamic-device" (render {
      devices = {
        denyAll = true;
        allow = [ "c 1:3 rwm" ];
        dynamic = [ ];
      };
    }))
  ) "rendered: ${render { }}")

  (check "config-render/dynamic-device-without-deny-all-throws" (renderThrows {
    devices = {
      denyAll = false;
      allow = [ ];
      dynamic = [
        {
          path = "/dev/kfd";
          perms = "rwm";
        }
      ];
    };
  }) "devices.dynamic requires devices.denyAll = true")

  (check "config-render/dynamic-device-outside-dev-throws" (renderThrows {
    devices = {
      denyAll = true;
      allow = [ ];
      dynamic = [
        {
          path = "/var/kfd";
          perms = "rwm";
        }
      ];
    };
  }) "devices.dynamic path must be a single /dev/ path without whitespace")

  (check "config-render/dynamic-device-bad-perms-throws" (renderThrows {
    devices = {
      denyAll = true;
      allow = [ ];
      dynamic = [
        {
          path = "/dev/kfd";
          perms = "x";
        }
      ];
    };
  }) "devices.dynamic perms must be a non-empty subset of r, w, m")

  (check "config-render/dynamic-device-duplicate-path-throws" (renderThrows {
    devices = {
      denyAll = true;
      allow = [ ];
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
  }) "duplicate devices.dynamic entry")

  # ── lib.lxcMounts ─────────────────────────────────────────────────────────────────
  (
    let
      got = lxcConfigLib.lxcMounts {
        home = "/home/example";
        categories = {
          a = {
            source = "/pool/work";
            home = "work";
          };
          b = {
            source = "/pool/media";
            home = "media";
          };
        };
        binds = [
          {
            source = "/pool/extra";
            target = "extra/one";
          }
        ];
      };
      entry = source: target: {
        inherit source target;
        fsType = "none";
        options = [
          "rbind"
          "create=dir"
        ];
      };
    in
    check "config-render/lxc-mounts-under-home-by-leaf-then-binds" (
      got == [
        (entry "/pool/media" "home/example/media")
        (entry "/pool/work" "home/example/work")
        (entry "/pool/extra" "extra/one")
      ]
    ) "got: ${builtins.toJSON got}"
  )
]
