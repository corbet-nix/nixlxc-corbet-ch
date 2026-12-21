# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/default.nix
#
# Container DEFINITIONS, as data: `nixlxc.containers.<name>` names what a container is made of
# (`rootfs`), what it's allowed to run as (`idmap`), how big it's allowed to get (`limits`),
# whether it starts with the host (`autostart`), and WHICH delivery categories it receives
# (`deliver`) -- never a host path. This module owns rendering all of that into a real liblxc
# `.config` document and -- WHEN THIS REPO OWNS THE RUNTIME -- keeping that file materialized at
# its canonical `lxcpath` location on
# every activation. It never runs `lxc-start`/`lxc-stop` itself -- see "What 'kept materialized'
# means, precisely" in this module's README, the same "declare, don't force" discipline nixvm's
# own `modules/guests` applies to `virsh define`.
#
# ALWAYS COMPOSED WITH modules/lxc-host.
# This module is not standalone and does not try to be. It reads `nixlxc.host.containersPath`
# directly to know where a rendered config belongs, and it asserts that exactly one runtime owner
# is declared -- `nixlxc.host.enable` (this repo installs liblxc and the lxcpath) or
# `nixlxc.host.runtimeManagedElsewhere` (something else already does). Neither set is a hard
# refusal, because a container config nothing can start is a file, not a container. `flake.nix`'s
# `default` module therefore imports the two together, and anything importing this one alone is
# expected to import that one too. Cited from modules/README.md, modules/containers/README.md and
# flake.nix; this is the note they mean.
#
# THIS IS THE MODULE THE WHOLE REPO EXISTS FOR: `deliver` (see container-options.nix)
# takes CATEGORY NAMES, resolved
# against `nixstorage.delivery.categories`, rather than a host path hardcoded as a string
# literal -- an unresolved name is a build error, never a silently-dropped mount.
#
# SCOPE -- what this module owns, so no knob has two managers:
#   OWNED : the per-container rootfs/idmap/limits/autostart/deliver data model; resolving
#           `deliver` entries against `nixstorage.delivery.categories` (defensively -- see
#           deliver.nix) and `idmap.base` against `nixiam.posix.identities` (also
#           defensively -- see idmap.nix);
#           rendering all of that to a real liblxc `.config` document (`lib/lxc-config.nix`)
#           and, when this repo owns the runtime, keeping that document materialized at
#           `nixlxc.host.containersPath`/<name>/config (under `runtimeManagedElsewhere` it
#           renders and stops -- installing it is the owner's, see that option)
#           on every activation.
#   NOT   : starting, stopping, or restarting a container. Materializing a `.config` file only
#           changes what a container WILL boot into next time something starts it -- it never
#           touches a container that is already running. Powering a container on or off is
#           always an operator action (`systemctl start lxc@<name>`, `lxc-start`/`lxc-stop`), or
#           the upstream `lxc.service` autostart pass this module's `autostart` flag feeds (see
#           modules/lxc-host's own header) -- never something a `nixos-rebuild switch` does on
#           this module's behalf.
#   NOT   : which datasets exist, or what shape they take -- `nixstorage.shape`'s job entirely.
#           This module only ever reads a category's already-resolved `source` path; it never
#           declares one.
#   NOT   : exporting anything over a network. A category with `mount = "nfs"` describes a fact
#           for a client-side mount module (nixshare); this module only ever binds a category's
#           `source` path locally, into a container's own mount namespace.
#   NOT   : owning uid/gid. `idmap.base` NAMES an identity in `nixiam.posix.identities`; this
#           module never invents, allocates, or holds a raw uid/gid of its own beyond the
#           `count` (a range SIZE, not an identity fact).
#   OWNED : the container's HARDWARE half -- network attachment (`network`, indexed from list
#           position), capability drops, `autodev`, the pre-start hook, the deny-then-allow
#           cgroup device policy, and general mount entries. This list said network was NOT
#           modeled and pointed at `extraConfig`; a real container needed all of it, and a
#           module whose escape hatch carries the substance is a text file with a Nix wrapper.
#
# ── WHAT "KEPT APPLIED" MEANS FOR AN LXC CONTAINER, PRECISELY ───────────────────────────────
# libvirt has a real, separate "declare" verb (`virsh define`) independent of whether a guest
# is running. liblxc has no equivalent: a container's `.config` file, sitting at
# `<lxcpath>/<name>/config`, IS its definition -- `lxc-start` simply reads whatever is there
# the moment it runs. So the honest analogue of "kept declared" here is narrower and more
# literal: this module renders the container's config as NixOS-managed data
# (`environment.etc."nixlxc/containers/<name>.config"`) and a per-container systemd oneshot
# materializes that exact text at the real path liblxc reads -- but ONLY when this repo owns
# the runtime, because ordering that copy needs facts an external owner holds -- ordered to
# run before the
# upstream `lxc.service` autostart pass (see modules/lxc-host) and on every activation
# otherwise. This oneshot only ever writes ONE file -- `<lxcpath>/<name>/config` -- and never
# touches `<lxcpath>/<name>/rootfs` or any other data a container owns. Creating the
# container's own `<lxcpath>/<name>/` directory the first time this runs is the same kind of
# narrowly-scoped, this-container-only side effect as `nixvm`'s render of a domain XML file:
# it is not shared infrastructure the way a bridge or a storage pool is (see nixvm's own
# `vm-host` SCOPE block for that boundary) -- nothing else has any claim on it.
{ probeFact, collectProbes }:
{
  lib,
  config,
  pkgs,
  ...
}:

let
  cfg = config.nixlxc.containers;
  lxcConfigLib = import ../../lib/lxc-config.nix { inherit lib; };

  # ── Concept parts, imported. Each file below is a verbatim move out of what used to be
  # one 987-line default.nix; ./default.nix keeps the SCOPE header, the option declaration,
  # and the final `config` assembly, and wires the parts here.
  containerOptions = import ./container-options.nix { inherit lib; };
  inherit (containerOptions) containerType;

  deliver = import ./deliver.nix {
    inherit
      lib
      probeFact
      config
      cfg
      ;
  };
  inherit (deliver) deliverAssertions;

  idmap = import ./idmap.nix {
    inherit
      lib
      probeFact
      config
      cfg
      ;
  };
  inherit (idmap) idmapAssertions;

  envelope = import ./envelope.nix {
    inherit
      lib
      probeFact
      config
      cfg
      ;
  };
  inherit (envelope) kindAssertions;

  render = import ./render.nix {
    inherit
      lib
      config
      cfg
      lxcConfigLib
      ;
    inherit (deliver) resolvedMountsFor;
    inherit (idmap) resolvedIdmapFor;
    inherit (envelope) effectiveMemoryMiB effectiveCpuCores effectiveContainersPath;
  };
  inherit (render) renderedConfigFor effectiveContainersPath effectiveHooksFor;

  # Every fact-probe's warnings, folded into the one list `config.warnings` below expects. Only
  # a genuinely COMPOSED-but-unresolved sibling (state "unresolved") ever contributes here --
  # states "absent" and "resolved" are both legitimate and silent, per `lib/facts.nix`'s own
  # header. Lives here (not in any one part file) because it folds all three parts' probes.
  factWarnings =
    (collectProbes [
      deliver.nixstorageCategoriesProbe
      idmap.nixiamPosixProbe
      envelope.nixhostEnvironmentsProbe
    ]).warnings;

  requiredFieldAssertions = lib.concatMap (
    name:
    lib.optional (cfg.${name}.rootfs.path == null) {
      assertion = false;
      message = "nixlxc.containers.${name}.rootfs.path must be set -- there is no default (see the option doc); which directory backs a specific container's rootfs is never a value worth guessing.";
    }
  ) (lib.attrNames cfg);
in
{
  options.nixlxc.containers = lib.mkOption {
    type = lib.types.attrsOf containerType;
    default = { };
    description = ''
      Container definitions, one attrset key per container name. Each renders to a real liblxc
      `.config` document kept materialized at `nixlxc.host.containersPath`/<name>/config -- see
      this file's own header for exactly what "kept materialized" does and does not mean.
    '';
  };

  config = lib.mkIf (cfg != { }) {
    assertions = [
      {
        # `runtimeManagedElsewhere` is the second way to satisfy this, and it is a DECLARATION
        # rather than a bypass: it says liblxc is running and somebody else owns it. The refusal
        # below still stands for the case it was written for -- a container declared with no host
        # at all, whose rendered config nothing can ever start.
        assertion = config.nixlxc.host.enable || config.nixlxc.host.runtimeManagedElsewhere;
        message = ''
          nixlxc.containers defines at least one container, but nothing says a host exists to run
          it on -- a rendered .config nothing can start is a declaration with no effect.

          Either let this repository manage the runtime: import modules/lxc-host alongside
          modules/containers and set nixlxc.host.enable = true.

          Or, if liblxc is already running here under some other owner (a bespoke module, a
          foreign-distro plane, an inherited setup being migrated), say so:
          nixlxc.host.runtimeManagedElsewhere = true. That installs nothing at all.

          READ THIS BEFORE SETTING IT: under that flag this module RENDERS AND STOPS. It does not
          install the rendered config at the lxcpath, because ordering that copy correctly needs
          two facts only the runtime's owner has -- which unit starts these containers, and what
          that unit must be ordered after. Guessing produced, on a real host: a wants-link to a
          unit that did not exist, a write that landed before the pool holding the target had
          mounted, and a rewrite of a live config AFTER the container had already started from it.
          So the rendered text is published (`/etc/nixlxc/containers/<name>.config`) and copying it
          into place is the owner's job. Name whatever does that in `nixlxc.host.materialisedBy`.
          A container whose config is never installed boots from a stale file indefinitely, with
          nothing to say so -- that is the failure this paragraph exists to prevent.

          `nixlxc.host.containersPath` is still required either way, because the renderer has to
          know where containers are kept.
        '';
      }
    ]
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: c:
        let
          bare = lib.filter (
            r:
            lib.elem r [
              "a"
              "a *:*"
            ]
          ) c.devices.allow;
        in
        lib.optional (bare != [ ]) {
          assertion = false;
          message = ''
            nixlxc: container `${name}` has a bare allow-everything device rule
            (${lib.concatMapStringsSep ", " (r: "\"${r}\"") bare}) in `devices.allow`.

            liblxc's own documentation: "An allowlist device rule `lxc.cgroup2.devices.allow = a`
            will cause LXC to instruct the kernel to allow access to all devices by default ...
            will cause all previous rules to be cleared." So this does not ADD a permission --
            it discards `devices.denyAll` and every rule above it, silently, leaving a container
            that reads as carefully restricted and is not restricted at all.

            That is not hypothetical: it is the exact string the legacy hand-written config this
            module replaces used, and removing it is what the deny-by-default policy was FOR.
            List the majors the container actually needs instead. If it genuinely needs every
            device, say so by leaving `denyAll = false` and the allowlist empty, which is
            liblxc's permissive default and at least reads as what it is.
          '';
        }
      ) cfg
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: c:
        lib.optional (c.hooks.useClxcGuard && c.hooks.preStart != null) {
          assertion = false;
          message = "nixlxc: container `${name}` sets both hooks.useClxcGuard and hooks.preStart are set -- they are mutually exclusive";
        }
        ++ lib.optional (c.hooks.useClxcGuard && config.nixlxc.host.clxcPackage == null) {
          assertion = false;
          message = "nixlxc: container `${name}` sets hooks.useClxcGuard requires nixlxc.host.clxcPackage != null (hooks.useClxcGuard requires nixlxc.host.clxcPackage)";
        }
        ++ lib.optional (c.devices.dynamic != [ ] && !c.devices.denyAll) {
          assertion = false;
          message = "nixlxc: container `${name}` devices.dynamic requires devices.denyAll = true";
        }
        ++
          lib.optional
            (lib.any (
              d:
              !(lib.hasPrefix "/dev/" d.path)
              || lib.hasInfix " " d.path
              || lib.hasInfix "\t" d.path
              || lib.hasInfix "\n" d.path
            ) c.devices.dynamic)
            {
              assertion = false;
              message = "nixlxc: container `${name}` devices.dynamic path must start with /dev/ and contain no whitespace";
            }
        ++ lib.optional (lib.any (d: builtins.match "[rwm]+" d.perms == null) c.devices.dynamic) {
          assertion = false;
          message = "nixlxc: container `${name}` devices.dynamic perms must match [rwm]+";
        }
        ++
          lib.optional
            (
              lib.length (map (d: d.path) c.devices.dynamic)
              != lib.length (lib.unique (map (d: d.path) c.devices.dynamic))
            )
            {
              assertion = false;
              message = "nixlxc: container `${name}` has a duplicate devices.dynamic path";
            }
        ++
          lib.optional
            (
              c.devices.dynamic != [ ]
              && !config.nixlxc.host.runtimeManagedElsewhere
              && config.nixlxc.host.clxcPackage == null
            )
            {
              assertion = false;
              message = "nixlxc: container `${name}` devices.dynamic requires nixlxc.host.clxcPackage when nixlxc manages the runtime";
            }
      ) cfg
    )
    ++ lib.concatLists (
      lib.mapAttrsToList (
        name: c:
        lib.optional (c.service.enable && config.nixlxc.host.runtimeManagedElsewhere) {
          assertion = false;
          message = "nixlxc: container `${name}` service.enable cannot be used with nixlxc.host.runtimeManagedElsewhere -- an external runtime owner starts containers itself, so this module must not emit a lifecycle unit for it.";
        }
        ++ lib.optional (c.service.enable && c.autostart && config.nixlxc.host.enableAutostart) {
          assertion = false;
          message = "nixlxc: container `${name}` service.enable with autostart = true conflicts with nixlxc.host.enableAutostart -- pick one boot path: the upstream lxc.service autostart pass, or the per-container lxc-${name}.service unit.";
        }
        ++ lib.optional (c.service.enable && builtins.match "[A-Za-z0-9._-]+" name == null) {
          assertion = false;
          message = "nixlxc: container `${name}` invalid name for service.enable -- the unit name lxc-${name}.service needs a name matching [A-Za-z0-9._-]+.";
        }
      ) cfg
    )
    ++ requiredFieldAssertions
    ++ deliverAssertions
    ++ idmapAssertions
    ++ kindAssertions;

    # THE SHARED READ CONTRACT'S OWN OUTPUT: state (c) on any of the three siblings this module
    # reads (nixstorage.delivery.categories, nixiam.posix.identities, nixhost.environments) warns
    # here even when nothing currently references the renamed fact -- see each probe's own
    # comment in deliver.nix/idmap.nix/envelope.nix, and `checks/default.nix`'s `factWiringResults`
    # for the proof that this fires.
    # THE ONE THING A RENDER-ONLY CONSUMER CAN GET SILENTLY WRONG. With the runtime owned
    # elsewhere this module renders and stops, so nothing here installs the config at the
    # lxcpath. A consumer who sets the flag and assumes otherwise gets a container that starts
    # from whatever file happens to be there and never picks up a change -- no error, no drift
    # report, just a declaration that quietly stops meaning anything. Say it once, at eval,
    # naming both files, rather than leaving it to an option description nobody re-reads.
    warnings =
      factWarnings
      ++
        lib.optional
          (
            config.nixlxc.host.runtimeManagedElsewhere
            && cfg != { }
            && config.nixlxc.host.materialisedBy == null
          )
          ''
            nixlxc: the LXC runtime here is declared as somebody else's
            (nixlxc.host.runtimeManagedElsewhere), so this module RENDERS the container config and
            does NOT install it. Nothing will copy /etc/nixlxc/containers/<name>.config to
            ${effectiveContainersPath}/<name>/config for you -- the runtime's owner must, and only
            the owner can order that correctly (after the storage holding the lxcpath, before
            whatever starts the container). Containers rendered here: ${lib.concatStringsSep ", " (lib.attrNames cfg)}.

            If something already does this, name it in `nixlxc.host.materialisedBy` -- that answers
            the question rather than muting it, and leaves the next reader a pointer to the thing
            doing the work.
          '';

    environment.etc = lib.mapAttrs' (name: _: {
      name = "nixlxc/containers/${name}.config";
      value.text = renderedConfigFor name;
    }) cfg;

    # MATERIALISATION IS OURS ONLY WHEN THE RUNTIME IS OURS.
    #
    # This oneshot orders itself `before = [ "lxc.service" ]` -- the upstream autostart unit this
    # repository's own host module enables. That is correct when we own the runtime and meaningless
    # when we do not: a foreign owner starts its containers from a unit of its own that this module
    # cannot name, so every ordering edge here is a guess, and the guesses were all wrong on the
    # first host to try it. Measured there:
    #
    #   * `lxc.service` did not exist at all, leaving a dangling
    #     /etc/systemd/system/lxc.service.wants/ symlink and no ordering against anything real;
    #   * the unit's only real edge was `After=local-fs.target`, reached at 1.6s, while the pool
    #     holding `containersPath` imported at 227s -- so `install -D` would create the config on
    #     the ROOT dataset and the later mount would occlude it, leaving invisible junk;
    #   * it rewrote the live file AFTER the container had already started from it, so the file on
    #     disk no longer described the running container and nothing could tell.
    #
    # None of that is fixable from in here, because the missing fact -- which unit starts these
    # containers, and what it must be ordered after -- belongs to the owner. So under
    # `runtimeManagedElsewhere` this module renders to `environment.etc` and stops. Materialising
    # from there is the owner's job, and the owner is the only party that can order it correctly
    # (infra's own consumer does it as an ExecStartPre in the very unit that starts the container,
    # which is the one ordering that cannot race).
    systemd.services = lib.optionalAttrs (!config.nixlxc.host.runtimeManagedElsewhere) (
      let
        lxcPkg = config.virtualisation.lxc.package;
        lxcStartBin = lib.getExe' lxcPkg "lxc-start";
        lxcWaitBin = lib.getExe' lxcPkg "lxc-wait";
        lxcStopBin = lib.getExe' lxcPkg "lxc-stop";
        bashBin = lib.getExe' pkgs.bash "bash";
        installBin = lib.getExe' pkgs.coreutils "install";
        clxcBin =
          if config.nixlxc.host.clxcPackage != null then
            lib.getExe' config.nixlxc.host.clxcPackage "clxc"
          else
            "/unset-clxc-package";

        materializeCmdFor =
          name: c:
          if c.devices.dynamic != [ ] then
            "${clxcBin} materialize /etc/nixlxc/containers/${name}.config ${effectiveContainersPath}/${name}/config"
          else
            "${installBin} -Dm0644 /etc/nixlxc/containers/${name}.config ${effectiveContainersPath}/${name}/config";

        managedUnitFor =
          name: c:
          let
            s = c.service;
          in
          {
            name = "lxc-${name}";
            value = {
              description =
                if s.description != null then
                  s.description
                else
                  "LXC container '${name}' (${effectiveContainersPath}/${name})";
              wantedBy = s.wantedBy;
              after = s.after;
              requires = s.requires;
              restartIfChanged = s.restartIfChanged;
              serviceConfig = {
                Type = "forking";
                RemainAfterExit = true;
                ExecStartPre = [ (materializeCmdFor name c) ] ++ s.extraExecStartPre;
                ExecStart = "${lxcStartBin} -n ${name} -P ${effectiveContainersPath}";
                ExecStartPost = "${lxcWaitBin} -n ${name} -P ${effectiveContainersPath} -s RUNNING -t ${toString s.waitRunningTimeoutSec}";
                ExecStop = "${bashBin} -c '${lxcStopBin} -n ${name} -P ${effectiveContainersPath} --timeout ${toString s.stopTimeoutSec} || ${lxcStopBin} -n ${name} -P ${effectiveContainersPath} -k'";
                TimeoutStartSec = s.timeoutStartSec;
                TimeoutStopSec = s.timeoutStopSec;
              };
            };
          };

        applyUnitFor = name: c: {
          name = "nixlxc-container-${name}-apply";
          value = {
            description = "Materialize the nixlxc container '${name}' config at its lxcpath location";
            after = [ "local-fs.target" ];
            before = lib.optional config.nixlxc.host.enableAutostart "lxc.service";
            wantedBy = [ "multi-user.target" ] ++ lib.optional config.nixlxc.host.enableAutostart "lxc.service";
            serviceConfig.Type = "oneshot";
            # `install -D` is idempotent and non-destructive: it only ever writes the single
            # `config` file, and only ever CREATES `<containersPath>/<name>/` the first time --
            # `<containersPath>/<name>/rootfs` (the container's actual filesystem content) is
            # never touched by this unit. See this file's own header for why that narrow,
            # this-container-only side effect is not the same kind of thing nixvm's own SCOPE
            # block warns hosts away from creating (a bridge, a storage pool -- shared
            # infrastructure with other claimants).
            script =
              if c.devices.dynamic != [ ] then
                ''
                  ${clxcBin} materialize \
                    /etc/nixlxc/containers/${name}.config \
                    ${effectiveContainersPath}/${name}/config
                ''
              else
                ''
                  ${installBin} -Dm0644 \
                    /etc/nixlxc/containers/${name}.config \
                    ${effectiveContainersPath}/${name}/config
                '';
          };
        };
      in
      lib.mapAttrs' (name: c: if c.service.enable then managedUnitFor name c else applyUnitFor name c) cfg
    );
  };
}
