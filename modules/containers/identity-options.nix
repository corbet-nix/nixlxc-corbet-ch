# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/identity-options.nix
#
# Part of modules/containers (imported by ./container-options.nix): the identity and
# startup third of the option inventory -- `rootfs.path`, `initCmd`, `deliver`,
# `idmap`, `autostart`. Moved here verbatim from ./container-options.nix. No option
# was added, removed, renamed, retyped, or re-defaulted in the move; the `checks`
# hardware fixture sets every one of them, so any drift fails `nix flake check`
# by name.

{
  lib,
  idmapType,
}:

{
  rootfs.path = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = null;
    example = "/var/lib/nixlxc/roots/example";
    description = ''
      Absolute host directory backing this container's `/` (liblxc's `dir:` rootfs mode --
      the only mode this first cut models; a zvol-backed or image-backed rootfs is future
      scope, same "declared honestly as absent, not silently half-built" stance as this
      module's other non-goals). NO DEFAULT: which directory (and which filesystem/dataset
      backs it) is a fact about this specific container, never a value worth guessing --
      same reasoning as nixvm's own `disks.<dev>.source`. nixlxc never creates, populates,
      or formats this directory; it must already exist.
    '';
  };

  initCmd = lib.mkOption {
    type = lib.types.str;
    default = "/sbin/init";
    description = ''
      What liblxc executes as PID 1 inside the container (`lxc.init.cmd`). The default is
      right for a full-system rootfs that boots its own init/systemd; point this at a single
      binary instead for an application container that runs one process and exits when it
      does.
    '';
  };

  deliver = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    example = [
      "media"
      "work"
    ];
    description = ''
      Names into `nixstorage.delivery.categories` -- NEVER a host path. Each resolved
      category's `source` is recursive-bind-mounted into this container at `/<home>`
      (the category's own `home` leaf, mounted at the container's filesystem ROOT -- see
      `lib/lxc-config.nix`'s own header for why a container gets no other notion of
      "home"). This is the whole point of this module's redesign over the legacy
      string-rendering implementation it replaces: a category name that does not exist in
      `nixstorage.delivery.categories` is a BUILD ERROR (see `deliverAssertions` in
      ./deliver.nix),
      never a silently-dropped mount -- something the legacy implementation, which
      hardcoded host paths as string literals with nothing to check them against, had no
      way to catch at all.

      What happens when `nixstorage` is not imported at all (its `delivery.categories`
      option does not even exist): every name here resolves to nothing, SILENTLY -- no
      mount is rendered for it, and no assertion fires. This is deliberate, not a gap: a
      cross-repo assertion that fails every host which has not yet adopted `nixstorage`
      would never be adoptable incrementally (see this module's own header comment on
      `nixstorageDeliveryDeclared`, and the repo README's "What nixstorage absence really
      means" for the full reasoning). The moment `nixstorage`'s delivery module IS
      imported, every name here is checked for real.
    '';
  };

  idmap = lib.mkOption {
    type = idmapType;
    default = { };
    description = "This container's uid/gid mapping. See `idmap.base`'s own description for the privileged-by-default posture and why an unresolved name always fails the build.";
  };

  autostart = lib.mkOption {
    type = lib.types.bool;
    default = false;
    description = ''
      Whether this container is started automatically at HOST boot, via the upstream
      `lxc.service`/`lxc-autostart` pass `nixlxc.host` wires up (never a bespoke mechanism
      of this module's own -- see modules/lxc-host's own header). Off by default: a
      newly-declared container should not silently start running before an operator has
      actually looked at it, the same reasoning nixvm's own `guests.<name>.autostart`
      states for libvirt's identical autostart flag.

      UNDER `nixlxc.host.runtimeManagedElsewhere` THIS OPTION RENDERS A LINE AND NOTHING
      READS IT. That mode exists precisely because the host's containers are started by
      somebody else's unit, so `lxc.service` is not present to run the autostart pass --
      `lxc.start.auto = 1` will not bring a container up, and `= 0` will not keep one down
      if the owning unit wants it. The flag is still worth stating there (it records a
      decision, which is the whole argument for printing both directions -- see
      `lib/lxc-config.nix`'s `autostartLine`), but the runtime owner is the only thing that
      can honour it, and this module cannot check that it did.
    '';
  };
}
