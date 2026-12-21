# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/service-options.nix
#
# Part of modules/containers (imported by ./container-options.nix): the opt-in
# per-container lifecycle unit options -- `service.enable`, `service.description`,
# `service.wantedBy`, `service.after`, `service.requires`,
# `service.restartIfChanged`, `service.extraExecStartPre`,
# `service.timeoutStartSec`, `service.waitRunningTimeoutSec`,
# `service.stopTimeoutSec`, `service.timeoutStopSec`. When `service.enable` is
# true, modules/containers emits a storage-gated `lxc-<name>.service` unit
# instead of the `nixlxc-container-<name>-apply` oneshot; see ./default.nix.

{ lib }:

{
  service = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Emit a per-container managed systemd unit `lxc-<name>.service`
        (`Type = forking`, `RemainAfterExit = true`) that materialises this
        container's config in `ExecStartPre` and starts it with `lxc-start`,
        instead of the default `nixlxc-container-<name>-apply` oneshot.
        Off by default: opting in is the one way this module starts a
        container itself, so it is never the silent default.
      '';
    };

    description = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "LXC container 'example' (/var/lib/nixlxc/containers/example)";
      description = ''
        The systemd unit `Description=` of `lxc-<name>.service`. `null` (the
        default) renders `LXC container '<name>' (<containersPath>/<name>)`.
      '';
    };

    wantedBy = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "example-storage.target" ];
      description = ''
        The systemd unit `WantedBy=` of `lxc-<name>.service` -- typically the
        storage target that gates this container's `containersPath` and rootfs,
        so the container only starts once its storage is mounted. Empty by
        default: an opted-in container is started by hand (`systemctl start
        lxc-<name>`) until a `WantedBy=` is stated.
      '';
    };

    after = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "local-fs.target" ];
      example = [ "example-storage.target" ];
      description = ''
        The systemd unit `After=` ordering of `lxc-<name>.service`.
      '';
    };

    requires = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "example-storage.target" ];
      description = ''
        The systemd unit `Requires=` of `lxc-<name>.service` -- units that must
        be present (and, with `After=`, already up) for this container to start.
      '';
    };

    restartIfChanged = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        The systemd unit `X-RestartIfChanged=` of `lxc-<name>.service`. False by
        default, so a host switch (`nixos-rebuild switch`) never reboots a
        running container just because its rendered config changed; set true
        only for a container that should restart when its unit changes.
      '';
    };

    extraExecStartPre = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/example/extra-pre" ];
      description = ''
        Additional systemd `ExecStartPre=` commands for `lxc-<name>.service`,
        appended after the in-unit config materialisation command, in order.
      '';
    };

    timeoutStartSec = lib.mkOption {
      type = lib.types.either lib.types.ints.positive lib.types.str;
      default = 360;
      example = "5min";
      description = ''
        The systemd unit `TimeoutStartSec=` of `lxc-<name>.service`, as declared
        (seconds as a positive int, or a systemd time span string).
      '';
    };

    waitRunningTimeoutSec = lib.mkOption {
      type = lib.types.ints.positive;
      default = 120;
      description = ''
        Seconds `lxc-wait -s RUNNING -t <n>` in `ExecStartPost=` waits for the
        container to reach the RUNNING state after `lxc-start`.
      '';
    };

    stopTimeoutSec = lib.mkOption {
      type = lib.types.ints.positive;
      default = 60;
      description = ''
        Grace period in seconds for `lxc-stop --timeout <n>` in `ExecStop=`
        before it falls back to `lxc-stop -k` (kill).
      '';
    };

    timeoutStopSec = lib.mkOption {
      type = lib.types.either lib.types.ints.positive lib.types.str;
      default = "150s";
      description = ''
        The systemd unit `TimeoutStopSec=` of `lxc-<name>.service`, as declared
        (seconds as a positive int, or a systemd time span string). The default
        leaves room for the graceful `lxc-stop --timeout` plus the `-k`
        fallback to run inside it.
      '';
    };
  };
}
