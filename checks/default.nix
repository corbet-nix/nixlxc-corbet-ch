# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix
#
# Two kinds of check, cheapest first -- the same split nixvm's own checks/default.nix uses:
#
#   1. "config-render/*" -- pure unit tests against lib/lxc-config.nix directly. No NixOS eval
#      at all: hand-built plain-value fixtures in, a string out, substring assertions on the
#      result. This is the whole reason that file is `lib`-only rather than living inside
#      modules/containers -- see its own header.
#
#   2. Everything else -- EVAL-TIME tests through real `nixosSystem` composition: does a host
#      importing modules/lxc-host (and modules/containers) evaluate at all, does the rendered
#      config/systemd service actually contain what the container declared, and -- the failing
#      direction, proven as deliberately as the passing one -- does a container missing a
#      required field, a host missing its required `containersPath`, an unresolved `deliver`
#      category (when nixstorage IS declared), or an unresolved `idmap.base` (declared or not)
#      all fail evaluation BY NAME rather than silently producing something half-formed. The
#      one case that must stay SILENT -- an unresolved `deliver` name when nixstorage is not
#      declared AT ALL -- gets its own check proving exactly that (see
#      "deliver/silent-when-nixstorage-entirely-absent" in ./eval-deliver.nix).
#
#   3. "fact-wiring/*" -- proves `lib.probeFact` (consumed from nixhost's own `lib/facts.nix` via
#      this repo's `nixhost` flake input, see flake.nix) actually distinguishes, THROUGH the real
#      `modules/containers` wiring, "sibling not composed" from "sibling composed but the exact
#      leaf this repo reads was renamed" for all
#      three siblings this repo reads (`nixstorage.delivery.categories`, `nixiam.posix.identities`,
#      `nixhost.environments`). The renamed case is the one this whole check group exists for:
#      before this repo adopted `lib.probeFact`, a rename landed in the exact same silent bucket
#      as the sibling never having been imported at all -- see `stub-modules.nix`'s own decoy
#      stubs, and `modules/containers/default.nix`'s own comments on each probe for the defect
#      this closes.
#
# Nothing here builds a container, starts liblxc, or runs a single line of a rendered script.
# That is exactly the boundary this repo exists to keep: nixlxc declares and renders, `nix
# flake check` proves the declaring and rendering, and nothing more.
#
# Layout: shared evaluators and fixtures live in ./fixtures.nix (single source, explicit plain
# arguments, no `_module.args`); each property group below defines only its own check list in
# the original order (`./eval-host-external.nix`, `./eval-hardware.nix`,
# `./eval-host-requirements.nix`, `./eval-envelope.nix`, `./eval-container.nix`,
# `./eval-deliver.nix`, `./eval-idmap.nix`, `./eval-fact-wiring.nix`, plus
# `./config-render.nix`). Positive cases compose the REAL sibling modules; the
# renamed-shape decoys in ./stub-modules.nix exist ONLY for the fact-wiring
# negative meta-tests. Message-pinned refusals stay on `failsWith`, never bare
# `buildFails`. This file is thin assembly: concatenate in the original order
# and force at eval.
{
  pkgs,
  lib,
  system,
  lxcHostModule,
  containersModule,
  deliveryModule,
  posixModule,
  nixhostModule,
  disksModule,
}:

let
  fixtures = import ./fixtures.nix {
    inherit
      lib
      system
      lxcHostModule
      containersModule
      deliveryModule
      posixModule
      nixhostModule
      disksModule
      ;
  };

  evalHostExternal = import ./eval-host-external.nix {
    inherit lib;
    inherit (fixtures)
      check
      evalNixos
      buildFails
      failsWith
      configText
      cfg-host-only
      cfg-external-runtime
      cfg-one-container
      ;
  };

  evalHardware = import ./eval-hardware.nix {
    inherit lib;
    inherit (fixtures)
      check
      buildFails
      failsWith
      configText
      baseHost
      cfg-hardware
      cfg-idmap-split
      ;
  };

  evalHostRequirements = import ./eval-host-requirements.nix {
    inherit lib;
    inherit (fixtures) check buildFails cfg-host-only;
  };

  evalEnvelope = import ./eval-envelope.nix {
    inherit lib nixhostModule;
    inherit (fixtures)
      check
      evalNixos
      buildFails
      failsWith
      configText
      baseHost
      nixhostName
      ;
  };

  evalContainer = import ./eval-container.nix {
    inherit lib nixhostModule;
    inherit (fixtures)
      check
      evalNixos
      buildFails
      configText
      baseHost
      cfg-one-container
      cfg-container-autostart
      ;
  };

  evalDeliver = import ./eval-deliver.nix {
    inherit lib deliveryModule;
    inherit (fixtures)
      check
      buildFails
      configText
      baseHost
      cfg-deliver-resolved
      cfg-deliver-nixstorage-absent
      ;
  };

  evalIdmap = import ./eval-idmap.nix {
    inherit lib posixModule;
    inherit (fixtures)
      check
      buildFails
      configText
      baseHost
      cfg-idmap-resolved
      ;
  };

  evalClxc = import ./eval-clxc.nix {
    inherit pkgs lib;
    inherit (fixtures)
      check
      evalNixos
      buildFails
      failsWith
      configText
      baseHost
      externalRuntimeHost
      ;
  };

  evalService = import ./eval-service.nix {
    inherit pkgs lib;
    inherit (fixtures)
      check
      evalNixos
      buildFails
      failsWith
      baseHost
      externalRuntimeHost
      ;
  };

  evalFactWiring = import ./eval-fact-wiring.nix {
    inherit lib;
    inherit (fixtures)
      check
      buildFails
      stubs
      baseHost
      quietContainer
      cfg-facts-all-faithful
      cfg-facts-none-composed
      cfg-facts-nixstorage-renamed
      cfg-facts-nixiam-renamed
      cfg-facts-nixhost-renamed
      ;
  };

  configRender = import ./config-render.nix {
    inherit lib;
    inherit (fixtures) check lxcConfigLib;
  };
in
{
  eval-tests =
    let
      results =
        evalHostExternal
        ++ evalHardware
        ++ evalHostRequirements
        ++ evalEnvelope
        ++ evalContainer
        ++ evalDeliver
        ++ evalIdmap
        ++ evalClxc
        ++ evalService
        ++ evalFactWiring;

      failed = builtins.filter (r: !r.ok) results;
      report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
    in
    if failed != [ ] then
      throw ''
        nixlxc eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
        ${report}
      ''
    else
      pkgs.runCommand "nixlxc-eval-tests" { passedCount = toString (builtins.length results); } ''
        echo "all $passedCount nixlxc eval tests passed"
        touch $out
      '';

  # ── Pure config-render checks: no nixosSystem at all -----------------------------------
  config-render-tests =
    let
      results = configRender;

      failed = builtins.filter (r: !r.ok) results;
      report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
    in
    if failed != [ ] then
      throw ''
        nixlxc config-render-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
        ${report}
      ''
    else
      pkgs.runCommand "nixlxc-config-render-tests" { passedCount = toString (builtins.length results); }
        ''
          echo "all $passedCount nixlxc config-render tests passed"
          touch $out
        '';
}
