# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-envelope.nix — the nixhost resource envelope (ceilings, kind agreement, both directions).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  evalNixos,
  buildFails,
  failsWith,
  configText,
  baseHost,
  nixhostModule,
  nixhostName,
}:
[
  # --- container required fields (failing direction, each named) -----------------
  (check "envelope/read-from-nixhost-renders-the-ceiling"
    (lib.hasInfix "lxc.cgroup2.memory.max = 536870912" (
      configText (evalNixos [
        baseHost
        nixhostModule
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
        {
          nixhost.environments.example-container = {
            kind = "lxc";
            resources.ram.limitMiB = 512;
          };
        }
      ]) "example-container"
    ))
    "the ceiling must come from nixhost.environments.<name>.resources, matched by name -- this module declares no envelope of its own"
  )

  (check "envelope/absent-nixhost-renders-NO-ceiling"
    (
      !(lib.hasInfix "lxc.cgroup2.memory.max" (
        configText (evalNixos [
          baseHost
          { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
        ]) "example-container"
      ))
    )
    "with no nixhost envelope there is no ceiling to render: an unbounded container is liblxc's own default and `null` already means exactly that in nixhost's vocabulary -- inventing a number here would be a resourcing decision made silently"
  )

  (check "envelope/absent-nixhost-still-builds"
    (
      !(buildFails [
        baseHost
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
      ])
    )
    "a container must still evaluate on a host that has never imported nixhost -- a cross-repo read that cannot be adopted incrementally will not be adopted"
  )

  (check "envelope/environment-with-unset-kind-still-builds"
    (
      !(buildFails [
        baseHost
        nixhostModule
        nixhostName
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
        # No resource claim on purpose: the real nixhost module refuses to guard a RAM
        # ceiling it cannot resolve (its own MIRROR + ASSERT-RESOLVED pair), so claiming
        # one here without nixram composed would fail the build on nixhost's own terms --
        # a different refusal than the one this check is about. The unset `kind` is the
        # whole subject; the real module's `kind` is likewise mandatory with no default.
        { nixhost.environments.example-container = { }; }
      ])
    )
    "nixhost's `kind` is mandatory with no default, so reading it when unset THROWS rather than yielding null -- `or null` does not catch that, only tryEval does. Without the guard, a host that declared an environment but had not yet said what kind it is fails to evaluate, with an error pointing at nixhost instead of at the omission"
  )

  # Pinned with `failsWith`, not just `buildFails`, so this stays green only when the
  # KIND assertion is the refusal -- not nixhost's own ceiling arithmetic (hence no
  # resource claim here either) and not its namespace-root assertion (hence nixhostName).
  (check "envelope/kind-disagreement-fails"
    (failsWith "builds an LXC container" [
      baseHost
      nixhostModule
      nixhostName
      { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
      { nixhost.environments.example-container.kind = "vm"; }
    ])
    "nixhost calling the same name a vm while this module builds an LXC container is two declarations disagreeing about what the thing IS -- nixhost would budget an envelope for the wrong kind and this module would read a ceiling meant for something else"
  )

  (check "envelope/matching-kind-builds-fine"
    (
      !(buildFails [
        baseHost
        nixhostModule
        nixhostName
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
        { nixhost.environments.example-container.kind = "lxc"; }
      ])
    )
    "kind = lxc agreeing with an LXC container must not fire -- the check is about disagreement, not about nixhost being present"
  )

]
