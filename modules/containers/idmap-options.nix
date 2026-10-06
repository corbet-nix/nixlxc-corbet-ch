# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/idmap-options.nix
#
# Part of modules/containers (imported by ./container-options.nix): the `idmapType`
# submodule -- `base` (a nixiam identity NAME, never a raw uid) and `count` (a range
# size, not an identity fact). Moved here verbatim from ./container-options.nix. No
# option was added, removed, renamed, retyped, or re-defaulted in the move.

{ lib }:

{
  idmapType = lib.types.submodule {
    options = {
      base = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "container-base";
        description = ''
          Name in `nixiam.posix.identities` this container's uid/gid 0 maps to on the HOST.
          `null` (the default) means NO idmap at all -- a privileged container, container
          root == host root, the same shared-init-userns posture this family's own legacy
          deployment used deliberately for its one real desktop LXC. Setting this turns the
          container unprivileged: its own uid/gid range `0..count-1` is remapped to
          `<resolved uid/gid>..<+count-1>` on the host.

          NEVER a raw uid: this field only accepts a NAME, resolved against
          `nixiam.posix.identities.<name>.uid`/`.gid` -- the same "a name has an owner, a raw
          number does not" reasoning `nixstorage.reconciler`'s own `leaves.<path>.identity`
          applies for the identical reason (see that option's own description in nixstorage).
          An unresolved name is ALWAYS a build error the moment this is set to anything other
          than `null` -- regardless of whether `nixiam` is even imported (unlike `deliver`,
          whose failure mode is a merely-missing mount; a silently-more-privileged
          container must never pass quietly). See this module's own header (./default.nix)
          for that asymmetry stated in full.
        '';
      };

      count = lib.mkOption {
        type = lib.types.ints.positive;
        default = 65536;
        description = ''
          Size of the uid/gid range mapped from container-side `0` to the host base `idmap.base`
          resolves to -- `65536` (a full 16-bit id space) is the conventional LXC/LXD default
          and enough for any container that doesn't itself run a nested unprivileged container.
          Not resolved from `nixiam.posix` -- a range SIZE is not a uid/gid fact, only the base
          is.
        '';
      };
    };
  };
}
