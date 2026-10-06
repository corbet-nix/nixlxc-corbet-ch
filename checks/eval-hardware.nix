# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-hardware.nix — the module-to-renderer join, per option (device rules, idmap u/g, mounts, network, devices, caps).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  buildFails,
  failsWith,
  configText,
  baseHost,
  cfg-hardware,
  cfg-idmap-split,
}:
[
  # ── The module -> renderer join, per option. Each of these fails if its wire is cut. ──
  # liblxc: a bare  allow rule clears every previous rule, so it does not add a
  # permission -- it discards denyAll and the whole allowlist above it, silently.
  (check "devices/a-bare-allow-everything-rule-is-refused"
    (failsWith "bare allow-everything device rule" [
      baseHost
      {
        nixlxc.containers.example-container = {
          rootfs.path = "/var/lib/nixlxc/roots/example";
          devices = {
            denyAll = true;
            allow = [
              "c 1:3 rwm"
              "a"
            ];
          };
        };
      }
    ])
    "a bare a rule clears denyAll and every rule above it, leaving a container that reads as restricted and is not"
  )

  (check "devices/an-ordinary-allowlist-is-still-accepted"
    (
      !(buildFails [
        baseHost
        {
          nixlxc.containers.example-container = {
            rootfs.path = "/var/lib/nixlxc/roots/example";
            devices = {
              denyAll = true;
              allow = [
                "c 1:3 rwm"
                "c *:* m"
              ];
            };
          };
        }
      ])
    )
    "refusing every allowlist would make the option unusable -- only the bare clear-everything form is wrong"
  )

  (check "idmap/u-and-g-are-not-interchangeable"
    (
      let
        t = configText cfg-idmap-split "example-container";
      in
      lib.hasInfix "lxc.idmap = u 0 100000 " t && lib.hasInfix "lxc.idmap = g 0 200000 " t
    )
    "text: ${configText cfg-idmap-split "example-container"} -- a uid base on the g line (or vice versa) gives the container a different privilege set than declared, and every other fixture here has uid == gid so it cannot see the swap"
  )

  (check "hardware/mounts-reach-the-render" (
    let
      t = configText cfg-hardware "example-container";
    in
    lib.hasInfix "lxc.mount.entry = /dev/example-node dev/example-node none bind,create=file 0 0" t
    && lib.hasInfix "lxc.mount.entry = tmpfs sys/example tmpfs ro,size=4k,create=dir 0 0" t
  ) "text: ${configText cfg-hardware "example-container"}")

  (check "hardware/network-reaches-the-render-indexed-by-position" (
    let
      t = configText cfg-hardware "example-container";
    in
    lib.hasInfix "lxc.net.0.type = veth" t
    && lib.hasInfix "lxc.net.0.link = example-br0" t
    && lib.hasInfix "lxc.net.0.flags = up" t
    && lib.hasInfix "lxc.net.0.name = eth0" t
    && lib.hasInfix "lxc.net.0.hwaddr = 00:16:3e:00:00:01" t
    && lib.hasInfix "lxc.net.1.link = example-br1" t
    && !(lib.hasInfix "lxc.net.1.flags" t)
  ) "text: ${configText cfg-hardware "example-container"}")

  (check "hardware/devices-reach-the-render-deny-first" (
    let
      t = configText cfg-hardware "example-container";
      parts = lib.splitString "lxc.cgroup2.devices.deny = a" t;
    in
    lib.length parts == 2
    && lib.hasInfix "lxc.cgroup2.devices.allow = c 1:3 rwm" (lib.elemAt parts 1)
    && lib.hasInfix "lxc.cgroup2.devices.allow = c 226:0 rwm" (lib.elemAt parts 1)
  ) "text: ${configText cfg-hardware "example-container"}")

  (check "hardware/caps-autodev-hook-and-arch-reach-the-render" (
    let
      t = configText cfg-hardware "example-container";
    in
    lib.hasInfix "lxc.cap.drop = sys_module sys_boot" t
    && lib.hasInfix "lxc.autodev = 1" t
    && lib.hasInfix "lxc.hook.pre-start = /example/guard.sh" t
    && lib.hasInfix "lxc.arch = linux32" t
  ) "text: ${configText cfg-hardware "example-container"}")

]
