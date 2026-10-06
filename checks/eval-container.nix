# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/eval-container.nix — the passing container render (config, ceilings absent by default, services, autostart).
#
# Extracted verbatim from checks/default.nix (same order); no assertion added,
# removed, or reworded. Shared fixtures arrive as explicit plain arguments.
{
  lib,
  check,
  evalNixos,
  buildFails,
  configText,
  baseHost,
  nixhostModule,
  cfg-one-container,
  cfg-container-autostart,
}:
[
  # --- the passing container composes and renders correctly ----------------------
  (check "one-container/toplevel-evaluates"
    (builtins.tryEval (
      builtins.seq (builtins.unsafeDiscardStringContext cfg-one-container.system.build.toplevel.drvPath) true
    )).success
    "expected a fully-specified container to evaluate cleanly"
  )

  (check "one-container/config-rendered-to-etc" (
    cfg-one-container.environment.etc ? "nixlxc/containers/example-container.config"
  ) "environment.etc keys: ${builtins.toJSON (builtins.attrNames cfg-one-container.environment.etc)}")

  (check "one-container/config-contains-rootfs"
    (lib.hasInfix "lxc.rootfs.path = dir:/var/lib/nixlxc/roots/example" (
      configText cfg-one-container "example-container"
    ))
    "text: ${configText cfg-one-container "example-container"}"
  )

  # A bare container renders NO memory or cpu ceiling: this module declares no envelope of
  # its own, so with no nixhost there is nothing to render. A default here would be a
  # resourcing decision made silently, and it would also disarm nixhost's oversubscription
  # arithmetic by rendering a number nixhost never summed.
  (check "one-container/config-omits-memory-limit-without-nixhost" (
    !(lib.hasInfix "lxc.cgroup2.memory.max" (configText cfg-one-container "example-container"))
  ) "text: ${configText cfg-one-container "example-container"}")

  (check "one-container/config-omits-cpu-limit-without-nixhost" (
    !(lib.hasInfix "lxc.cgroup2.cpu.max" (configText cfg-one-container "example-container"))
  ) "text: ${configText cfg-one-container "example-container"}")

  (check "envelope/cpu-quota-from-nixhost-renders"
    (lib.hasInfix "lxc.cgroup2.cpu.max = 400000 100000" (
      configText (evalNixos [
        baseHost
        nixhostModule
        { nixlxc.containers.example-container.rootfs.path = "/var/lib/nixlxc/roots/example"; }
        {
          nixhost.environments.example-container = {
            kind = "lxc";
            resources.cpu.quotaCores = 4;
          };
        }
      ]) "example-container"
    ))
    "a cpu quota declared in nixhost must reach the rendered cgroup line -- 4 cores over a fixed 100ms period"
  )

  # Counterpart to config-render/autostart-false-states-the-decision-rather-than-omitting-it:
  # the default is still OFF, and now it says so in the rendered config instead of leaving a
  # reader to infer it from an absent line.
  (check "one-container/config-states-autostart-off-by-default" (lib.hasInfix "lxc.start.auto = 0" (
    configText cfg-one-container "example-container"
  )) "text: ${configText cfg-one-container "example-container"}")

  (check "one-container/config-omits-idmap-by-default" (
    !(lib.hasInfix "lxc.idmap" (configText cfg-one-container "example-container"))
  ) "text: ${configText cfg-one-container "example-container"}")

  (check "one-container/apply-service-rendered"
    (cfg-one-container.systemd.services ? "nixlxc-container-example-container-apply")
    "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-one-container.systemd.services)}"
  )

  (check "one-container/apply-service-installs-to-containersPath" (lib.hasInfix
    "/var/lib/nixlxc/containers/example-container/config"
    cfg-one-container.systemd.services."nixlxc-container-example-container-apply".script
  ) "script: ${cfg-one-container.systemd.services."nixlxc-container-example-container-apply".script}")

  (check "one-container/apply-service-ordered-before-lxc-service"
    (lib.elem "lxc.service"
      cfg-one-container.systemd.services."nixlxc-container-example-container-apply".before
    )
    "before: ${
      builtins.toJSON cfg-one-container.systemd.services."nixlxc-container-example-container-apply".before
    }"
  )

  # --- autostart = true reaches the rendered config -------------------------------
  (check "container-autostart/config-contains-start-auto" (lib.hasInfix "lxc.start.auto = 1" (
    configText cfg-container-autostart "example-container"
  )) "text: ${configText cfg-container-autostart "example-container"}")

]
