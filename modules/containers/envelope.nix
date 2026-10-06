# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/envelope.nix
#
# Part of modules/containers (imported by ./default.nix): the nixhost half -- the
# `nixhost.environments` probe, the resource-envelope accessors (RAM/CPU, matched by name;
# this module declares no envelope of its own), and the `kind` cross-check. Moved verbatim.

{
  lib,
  probeFact,
  config,
  cfg,
}:

let
  # ── The resource envelope is NOT declared here. It is read from nixhost. ──────────────────
  #
  # Declaring `limits.memoryMiB`/`limits.cpuCores` here would be a fact with two owners: `nixhost`
  # already declares `environments.<name>.resources.ram.limitMiB` and `.cpu.quotaCores`, and it
  # owns the only arithmetic nothing else can do -- summing every environment's claim at each
  # level of the tree and refusing to evaluate when a node's children claim more than that node
  # has.
  #
  # A second ceiling here does not merely duplicate; it DISARMS that check. nixhost would go on
  # summing numbers nobody rendered while this module rendered different ones, which is worse
  # than having no assertion at all, because it reads as coverage. nixhost's own substrate
  # contract states the rule: a substrate must not declare a second resource envelope.
  #
  # Matched BY NAME: `nixlxc.containers.<name>` reads
  # `nixhost.environments.<name>.resources`. Read through `lib.probeFact` (the CONFIG namespace
  # `nixhost` is probed defensively -- never `imports`ed -- exactly as before) rather than a bare
  # `config.nixhost.environments or { }`: the bare form cannot tell "nixhost not imported here"
  # from "nixhost IS imported but `environments` itself moved or was renamed", and the second one
  # is the exact defect class this module's probes close (see deliver.nix/idmap.nix for the other
  # two). A host that has never
  # imported nixhost still evaluates either way; the difference is that a rename now warns
  # (`config.warnings` in ./default.nix, via the folded `factWarnings` there) instead of silently
  # behaving as if nixhost were never imported at
  # all. NOTE: this repo's flake takes nixhost as a flake input (see flake.nix) only to consume
  # its `lib.probeFact`/`lib.collectProbes` mechanism -- the defensive, no-`imports`-required read
  # of `nixhost.environments` described here does not itself depend on that input.
  #
  # Absent nixhost, or an environment nixhost does not declare, renders NO cgroup ceiling. That
  # is deliberate and it is not a silent downgrade: an unbounded container is liblxc's own
  # default, and `null` already means exactly "no enforced limit" in nixhost's vocabulary. The
  # asymmetry with `idmap` (see idmap.nix) is intentional -- an unbounded container is an
  # ordinary configuration, whereas a silently-more-privileged one never is.
  nixhostEnvironmentsProbe = probeFact {
    inherit config;
    namespace = "nixhost";
    path = [ "environments" ];
    fallback = { };
  };
  hostEnvs = nixhostEnvironmentsProbe.value;

  envelopeFor = name: (hostEnvs.${name} or { }).resources or null;
  effectiveMemoryMiB =
    name:
    let
      e = envelopeFor name;
    in
    if e == null then null else e.ram.limitMiB;
  effectiveCpuCores =
    name:
    let
      e = envelopeFor name;
    in
    if e == null then null else e.cpu.quotaCores;
  effectiveContainersPath =
    if config.nixlxc.host.containersPath != null then
      config.nixlxc.host.containersPath
    else
      "/unset-containers-path";

  # ── Cross-check against nixhost: the two declarations must agree on WHAT this is ───────────
  #
  # `nixlxc.containers.foo` and `nixhost.environments.foo` describe the same object from two
  # sides -- the substrate that builds it and the host that budgets for it. If nixhost has been
  # told that `foo` is a VM while this module is building it as an LXC container, one of those is
  # wrong, and the consequence is not cosmetic: nixhost's envelope arithmetic would be budgeting
  # for the wrong KIND of thing, and this module would silently read a ceiling meant for
  # something else.
  #
  # Only checked when nixhost actually declares that name -- a container with no corresponding
  # environment is the ordinary un-adopted case, not an error.
  kindAssertions = lib.concatMap (
    name:
    # ⚠ `or null` IS NOT ENOUGH HERE, and this cost a real bug. nixhost's `kind` option has NO
    # default: it is mandatory, precisely so an unclassifiable environment cannot slip through.
    # So when nixhost declares an environment but its `kind` is unset, reading it does not yield
    # null -- it raises NixOS's "option accessed but has no value defined". The `or` idiom only
    # catches a MISSING ATTRIBUTE; it does not catch a `throw` from an option that exists and has
    # no value. Measured directly: `tryEval (... .kind or null)` returns success = false.
    #
    # Without tryEval, a host that declared an environment and simply had not yet said what kind
    # it was would fail to evaluate with an error pointing at nixhost rather than at the omission.
    let
      declared =
        let
          r = builtins.tryEval ((hostEnvs.${name} or { }).kind or null);
        in
        if r.success then r.value else null;
    in
    lib.optional (declared != null && declared != "lxc") {
      assertion = false;
      message = "nixlxc.containers.${name} builds an LXC container, but nixhost.environments.${name}.kind = \"${declared}\". The same name is declared as two different kinds of thing: nixhost is budgeting an envelope for a ${declared} while this module renders an LXC config against it. Rename one, or correct the kind.";
    }
  ) (lib.attrNames cfg);
in
{
  inherit
    nixhostEnvironmentsProbe
    hostEnvs
    envelopeFor
    effectiveMemoryMiB
    effectiveCpuCores
    effectiveContainersPath
    kindAssertions
    ;
}
