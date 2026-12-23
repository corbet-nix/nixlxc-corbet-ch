# nixlxc

`nixlxc` provides two NixOS modules for running LXC containers on NixOS: `nixlxc.host`
declares the LXC host stance, and `nixlxc.containers` declares container definitions as
data. Each container is rendered to a real liblxc `.config` document. When this repository
owns the runtime, a per-container systemd oneshot installs that document at its `lxcpath`
location. Neither module starts, stops, or restarts a container.

In the family of substrate repositories, `nixlxc` is the LXC substrate: `nixk3s` runs k3s,
`nixvm` runs libvirt guests, `nixpods` runs Podman containers, and `nixlxc` runs LXC
containers. Storage categories are owned by `nixstorage`, uid/gid identities by `nixiam`,
and host facts by `nixhost`. None of these repositories owns another.

## Scope

- `modules/lxc-host` owns whether liblxc runs and which directory is the `lxcpath`
  (`nixlxc.host.containersPath`). It declares that directory; it never creates, mounts, or
  formats it. It enables the upstream `lxc.service` unit so that liblxc's own
  `lxc-autostart` pass reads each container's `lxc.start.auto` flag at host boot.
- `modules/containers` owns the per-container definition, renders it to a liblxc
  `.config` document, and installs that document at
  `<containersPath>/<name>/config` when this repository owns the runtime.
- Neither module calls `lxc-start`, `lxc-stop`, or `systemctl start lxc@<name>` by
  default. Starting and stopping containers is an operator action -- except for a
  container that opts in with `service.enable = true`, whose own `lxc-<name>.service`
  unit (default off, `restartIfChanged = false`) does start and stop it.

## Options

### `nixlxc.host`

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixlxc.host.enable` | bool | `false` | Install and enable the liblxc runtime, install `config.virtualisation.lxc.package` in `environment.systemPackages`, set `virtualisation.lxc.systemConfig` to the declared `lxcpath`, and enable the packaged `lxc.service` unit (unless `enableAutostart` is `false`). |
| `nixlxc.host.runtimeManagedElsewhere` | bool | `false` | Declare that liblxc is already running under another owner; this module then installs nothing and `modules/containers` renders but does not materialise container configs. |
| `nixlxc.host.materialisedBy` | null or str | `null` | Name the mechanism that installs rendered configs when `runtimeManagedElsewhere` is set; setting it suppresses the corresponding warning. |
| `nixlxc.host.containersPath` | null or str | `null` (required) | The existing `lxcpath` directory; each container lives at `<containersPath>/<name>/`. Required whenever `enable` or `runtimeManagedElsewhere` is set. |
| `nixlxc.host.clxcPackage` | null or package | `null` | Optional `clxc` package providing `bin/clxc` (`clxc guard` / `clxc materialize`). Required when a container sets `hooks.useClxcGuard`, or has non-empty `devices.dynamic` while this repository owns the runtime. |
| `nixlxc.host.enableAutostart` | bool | `true` | Enable the upstream `lxc.service` boot-time autostart pass (`wantedBy = [ "multi-user.target" ]`). Set `false` to omit `systemd.services.lxc` when containers are started by their own storage-gated units. |
| `nixlxc.host.trustedBridges` | list of str | `[ ]` | Existing host bridges attached to LXC containers to add to `networking.firewall.trustedInterfaces`. This module never creates or configures a bridge. |

### `nixlxc.containers`

`nixlxc.containers` is an attribute set keyed by container name. The first row is the
option itself; every other row is relative to `nixlxc.containers.<name>`.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixlxc.containers` | attrs of submodule | `{ }` | Container definitions, one attribute per container name. |
| `rootfs.path` | null or str | `null` (required) | Absolute host directory backing the container's `/` (liblxc `dir:` rootfs mode); it must already exist. |
| `initCmd` | str | `"/sbin/init"` | Program liblxc executes as PID 1 inside the container (`lxc.init.cmd`). |
| `deliver` | list of str | `[ ]` | Category names in `nixstorage.delivery.categories` to bind into the container; never host paths. |
| `idmap` | submodule | `{ }` | The container's uid/gid mapping. |
| `idmap.base` | null or str | `null` | Identity name in `nixiam.posix.identities` that container uid/gid 0 maps to; `null` means no idmap (privileged). |
| `idmap.count` | positive int | `65536` | Size of the contiguous uid/gid range mapped from container-side 0. |
| `autostart` | bool | `false` | Whether liblxc's autostart pass starts this container at host boot (`lxc.start.auto`); honoured only when this repository owns the runtime. |
| `mountAuto` | str | `"cgroup:mixed proc:mixed sys:mixed"` | Value of `lxc.mount.auto`, rendered verbatim. |
| `seccompProfile` | null or str | `null` | Path to a seccomp profile (`lxc.seccomp.profile`); `null` renders no key. |
| `apparmorProfile` | null or str | `null` | AppArmor profile (`lxc.apparmor.profile`); `null` renders no key. |
| `arch` | str | `"linux64"` | liblxc architecture personality (`lxc.arch`). |
| `network` | list of submodule | `[ ]` | Network interfaces, indexed in liblxc keys by list position; empty renders no network keys. |
| `network.*.type` | str | `"veth"` | Interface type (`lxc.net.<n>.type`). |
| `network.*.link` | null or str | `null` | Host bridge the interface attaches to. |
| `network.*.up` | bool | `true` | Whether liblxc brings the interface up at start. |
| `network.*.name` | null or str | `null` | Interface name inside the container; unset lets liblxc choose. |
| `network.*.hwaddr` | null or str | `null` | Fixed MAC address; unset lets liblxc generate one per start. |
| `capabilities.drop` | list of str | `[ ]` | Capabilities dropped from the container (`lxc.cap.drop`), without the `CAP_` prefix. |
| `autodev` | bool | `false` | Mount and populate a fresh tmpfs `/dev` at every start (`lxc.autodev = 1`). |
| `hooks.preStart` | null or str | `null` | Absolute host path to an executable run before the container starts (`lxc.hook.pre-start`). |
| `hooks.useClxcGuard` | bool | `false` | Wire `clxc` from `nixlxc.host.clxcPackage` as `lxc.hook.pre-start`; mutually exclusive with `hooks.preStart`. |
| `devices.denyAll` | bool | `false` | Emit `lxc.cgroup2.devices.deny = a` before the allow list. |
| `devices.allow` | list of str | `[ ]` | cgroup2 device rules in `<type> <major>:<minor> <perms>` form. |
| `devices.dynamic` | list of submodule | `[ ]` | Dynamic device markers (`path` under `/dev/`, `perms` subset of `rwm`) rendered as `# nixlxc.dynamic-device` comments after the allow list; requires `devices.denyAll`. |
| `mounts` | list of submodule | `[ ]` | General `lxc.mount.entry` lines for hardware and other stated-outright mounts. |
| `mounts.*.source` | str | required | Host path, or filesystem name for a virtual mount. |
| `mounts.*.target` | str | required | Container-relative target path. |
| `mounts.*.fsType` | str | `"none"` | Filesystem type for the mount entry. |
| `mounts.*.options` | list of str | `[ "bind" "create=file" ]` | Comma-joined mount options. |
| `extraConfig` | lines | `""` | Raw liblxc config lines appended verbatim as an escape hatch. |
| `service` | submodule | `{ }` | Opt-in per-container managed systemd unit (`lxc-<name>.service`); default off keeps the `nixlxc-container-<name>-apply` oneshot. |
| `service.enable` | bool | `false` | Emit `lxc-<name>.service` (`Type = forking`, `RemainAfterExit = true`) with in-unit config materialisation in `ExecStartPre` instead of the apply oneshot. |
| `service.description` | null or str | `null` | Unit `Description=`; `null` renders `LXC container '<name>' (<containersPath>/<name>)`. |
| `service.wantedBy` | list of str | `[ ]` | Unit `WantedBy=` -- typically the storage-gating target. |
| `service.after` | list of str | `[ "local-fs.target" ]` | Unit `After=` ordering. |
| `service.requires` | list of str | `[ ]` | Unit `Requires=`. |
| `service.restartIfChanged` | bool | `false` | Unit `X-RestartIfChanged=`; `false` means a host switch never reboots a running container. |
| `service.extraExecStartPre` | list of str | `[ ]` | Extra `ExecStartPre=` commands after the materialisation command. |
| `service.timeoutStartSec` | positive int or str | `360` | Unit `TimeoutStartSec=`, as declared. |
| `service.waitRunningTimeoutSec` | positive int | `120` | Seconds `lxc-wait -s RUNNING -t <n>` (`ExecStartPost=`) waits for RUNNING. |
| `service.stopTimeoutSec` | positive int | `60` | Grace seconds for `lxc-stop --timeout <n>` (`ExecStop=`) before the `-k` fallback. |
| `service.timeoutStopSec` | positive int or str | `"150s"` | Unit `TimeoutStopSec=`, as declared. |

## Rendering and materialisation

`lib/lxc-config.nix` is a pure renderer: it takes plain Nix values and returns the
container's `.config` text. It emits `lxc.uts.name`, `lxc.arch`, `lxc.rootfs.path =
dir:<rootfsPath>`, `lxc.init.cmd`, the pre-start hook, network interfaces, dropped
capabilities, `lxc.autodev`, `lxc.mount.auto`, seccomp and AppArmor settings, the
deny-then-allow device policy with any `# nixlxc.dynamic-device` markers after it, idmap
lines, memory and CPU limits, `lxc.start.auto` in both directions, delivered mounts,
general mount entries, and `extraConfig`.

For every entry in `nixlxc.containers`, `modules/containers` publishes the rendered text at
`environment.etc."nixlxc/containers/<name>.config"`. Unless
`nixlxc.host.runtimeManagedElsewhere` is set, it also creates a systemd oneshot named
`nixlxc-container-<name>-apply` that copies that file to
`<containersPath>/<name>/config`. The oneshot is ordered after `local-fs.target` and
before `lxc.service`, and is wanted by `multi-user.target` and `lxc.service`. It writes
only that one file; it never touches `<containersPath>/<name>/rootfs`. A container
with `service.enable = true` gets no apply oneshot; instead it gets a managed
`lxc-<name>.service` unit (`Type = forking`, `RemainAfterExit = true`) whose
`ExecStartPre` materialises the config in-unit (`clxc materialize` when
`devices.dynamic != [ ]`, else `install -Dm0644`), whose `ExecStart` is
`lxc-start`, whose `ExecStartPost` waits for RUNNING, and whose `ExecStop` is a
graceful `lxc-stop --timeout` falling back to `lxc-stop -k`. Its
`wantedBy`/`after`/`requires` gate it on storage, and `restartIfChanged` defaults to
`false` so a host switch never reboots a running container. A non-service
container's apply oneshot keeps its `lxc.service` ordering and wants only while
`nixlxc.host.enableAutostart` is true.

When `nixlxc.host.clxcPackage` is set, a container may set `hooks.useClxcGuard = true`
to wire that `clxc` binary directly as `lxc.hook.pre-start` (liblxc passes the container
name as argv[1], which `clxc` accepts for its pre-start guard). A container with
non-empty `devices.dynamic` is materialised by `clxc materialize` instead of the plain
`install -Dm0644` copy, resolving each marker to an exact cgroup2 device rule before
start; under `runtimeManagedElsewhere` the external owner performs that resolution and
`clxcPackage` may stay `null`.

With `nixlxc.host.runtimeManagedElsewhere = true`, the module publishes the rendered file
but does not install it, and emits an evaluation warning unless
`nixlxc.host.materialisedBy` is set.

The resource ceiling is not declared by this repository. It is read by name from
`nixhost.environments.<name>.resources`: `ram.limitMiB` renders
`lxc.cgroup2.memory.max`, and `cpu.quotaCores` renders `lxc.cgroup2.cpu.max` with a fixed
100000 µs period. If `nixhost` is absent or does not declare `resources` for that
environment, no ceiling line is rendered.

`deliver` names are resolved against `nixstorage.delivery.categories`. Each resolved
category's `source` is recursive-bind-mounted at the category's own `home` leaf under the
container's filesystem root. `idmap.base` names are resolved against
`nixiam.posix.identities`, using the identity's `uid` and `gid` (an unset `gid` is
treated as equal to the `uid`).

### Refusals and warnings

Evaluation fails, by name, when:

- `nixlxc.host.containersPath` is unset while `enable` or `runtimeManagedElsewhere` is
  set;
- `nixlxc.host.enable` and `nixlxc.host.runtimeManagedElsewhere` are both true;
- `nixlxc.host.trustedBridges` is non-empty while `nixlxc.host.runtimeManagedElsewhere` is
  true;
- a container is declared with neither runtime owner set;
- a container's `rootfs.path` is unset;
- a `devices.allow` entry is `"a"` or `"a *:*"`;
- both `hooks.useClxcGuard` and `hooks.preStart` are set for one container;
- `hooks.useClxcGuard` is set without `nixlxc.host.clxcPackage`;
- `devices.dynamic` is non-empty without `devices.denyAll = true`, a path outside `/dev/`
  or with whitespace, perms outside `[rwm]+`, a duplicate path, or (while this repository
  owns the runtime) without `nixlxc.host.clxcPackage`;
- a `deliver` name does not resolve while `nixstorage.delivery` is composed;
- an `idmap.base` name does not resolve, whether or not `nixiam` is composed;
- `nixhost.environments.<name>.kind` is declared and is not `"lxc"`;
- a container sets `service.enable = true` while `nixlxc.host.runtimeManagedElsewhere`
  is true;
- a container sets `service.enable = true` with `autostart = true` while
  `nixlxc.host.enableAutostart` is true;
- a container sets `service.enable = true` with a name outside `[A-Za-z0-9._-]+`.

Evaluation warns when a composed sibling namespace exists but the exact leaf read is
missing or renamed (`nixstorage.delivery.categories`, `nixiam.posix.identities`, or
`nixhost.environments`), and when `runtimeManagedElsewhere` is set with containers
declared but `materialisedBy` is unset.

## Usage

```nix
# flake.nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixlxc = {
      url = "git+https://git.corbet.ch/corbet-nix/nixlxc-corbet-ch.git?allRefs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
}
```

```nix
# configuration.nix
{ inputs, ... }:
{
  imports = [ inputs.nixlxc.nixosModules.default ]; # lxc-host + containers

  nixlxc.host = {
    enable = true;
    containersPath = "/var/lib/nixlxc/containers";
  };

  nixlxc.containers.example-container = {
    rootfs.path = "/var/lib/nixlxc/roots/example-container";
    initCmd = "/sbin/init";
    autostart = false;
  };
}
```

Importing `nixosModules.containers` alone is not sufficient: it reads
`nixlxc.host.containersPath` and asserts that a runtime owner is declared. Use
`nixosModules.default`, or import `nixosModules.lxc-host` alongside it.

## Flake outputs

| Output | Contents |
|---|---|
| `nixosModules.lxc-host` | The LXC host module (`modules/lxc-host`). |
| `nixosModules.containers` | The container-definition module (`modules/containers`). |
| `nixosModules.default` | A module importing both of the above. |
| `lib.mkContainerConfig` | The pure rendering function from `lib/lxc-config.nix`, usable without a NixOS evaluation. |
| `lib.lxcMounts` | Categories (`source`, `home`) under a home directory inside a container, plus stated binds, as `mounts` entries; which categories a container takes is the caller's decision. |
| `checks.x86_64-linux.eval-tests` | 82 evaluation-time checks through real `lib.nixosSystem` composition. |
| `checks.x86_64-linux.config-render-tests` | 33 pure unit checks against `lib/lxc-config.nix`, with no NixOS evaluation. |
| `formatter.x86_64-linux` | `nixfmt-rfc-style`. |

The flake declares no `packages`, `homeManagerModules`, or `systemManagerModules`
outputs. `checks` and `formatter` are defined for `x86_64-linux` only.

## Checks and tests

`checks.x86_64-linux.eval-tests` composes real NixOS systems with the real sibling modules
(`nixstorage` delivery and disks, `nixiam` posix, `nixhost`) and checks both the passing
and failing directions. Its 82 cases cover:

- host-only evaluation, the external-runtime mode, and host requirements (`lxc.enable`,
  `lxcpath`, the enabled `lxc.service`, and the absence of apply services on a host-only
  configuration);
- hardware wiring: network, mounts, devices, capabilities, autodev, hooks, and arch
  reaching the rendered text;
- resource envelopes read from `nixhost`, including the absent-nixhost and kind-mismatch
  cases;
- container rendering, autostart, and the apply oneshot's contents and ordering;
- `deliver` resolution and refusal, plus the deliberately silent case when `nixstorage` is
  absent entirely;
- `idmap` resolution and refusal, including the case where `nixiam` is absent entirely;
- fact wiring: a renamed sibling leaf produces exactly one warning and does not fail the
  build, while absent and faithful sibling compositions produce no warning.

`checks.x86_64-linux.config-render-tests` calls `lib/lxc-config.nix` directly with
hand-built values and asserts on the returned string: rootfs mode, indexed network keys,
device deny-before-allow ordering, mount-entry shape, idmap lines, memory and CPU lines,
autostart in both directions, confinement defaults, and refusal of malformed mount entries.

Neither check builds a container, starts liblxc, or runs a rendered script. Run them with:

```sh
nix flake check
```

In CI, `.ci/ccid.toml` declares the check selectors `native`, `eval`, `list`, and
`all-systems`, and `.ci/run-cached.sh` runs the selected checks through the pinned `ccid`
runner. The `verify` job runs on push and pull request with `native` and `list`; the
`heavy` job is manual and runs `all-systems`.

## Sibling integration

This flake takes three family repositories as inputs:

- `nixstorage` and `nixiam` are checks-only inputs. `modules/containers` reads
  `nixstorage.delivery.categories` and `nixiam.posix.identities` defensively from the
  evaluated `config`, so a consumer of `nixosModules.containers` does not need either as
  a flake input and does not need their modules imported.
- `nixhost` is an input for `lib.probeFact` and `lib.collectProbes` only. Those helpers
  are closed over when `nixosModules.containers` is built. A consumer does not need to
  import `nixhost.nixosModules.nixhost`.

No sibling `nix*` repository lists this repository as a flake input.

To make `deliver` and `idmap.base` names resolve, a host can also import
`nixstorage.nixosModules.delivery` and `nixiam.nixosModules.posix` and declare matching
entries. Importing the delivery module arms the unknown-category refusal; importing the
posix module makes identity names resolvable. `nixhost.environments` is read if that
module is composed, but it is not required.

The study [`studies/adopting-a-live-container.md`](studies/adopting-a-live-container.md)
records the issues found when adopting an already-running container.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
