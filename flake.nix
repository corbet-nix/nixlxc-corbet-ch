# SPDX-License-Identifier: MIT OR Apache-2.0
{
  description = "A declarative home for LXC container workloads on NixOS -- an LXC host stance plus container definitions as data, where WHAT a container receives (storage categories, a uid/gid identity) is named, never restated as a host path or a raw number. The peer of nixk3s (bare metal running k3s), nixvm (bare metal running VMs) and nixpods (bare metal running podman): nixlxc is bare metal running LXC containers, and none of the four owns another.";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  # `nixstorage` + `nixiam`: checks-only inputs. This repo's modules read
  # `nixstorage.delivery.categories` / `nixiam.posix.identities` defensively
  # (see modules/containers's probes) and a consumer importing
  # `nixosModules.containers` never needs either sibling composed -- so neither
  # is a runtime dependency of this flake's modules. They ARE composed in
  # `checks` (below), where the real sibling modules replace the former
  # positive stubs (see checks/stub-modules.nix's header): the resolution and
  # gating logic is proven against the real option shapes rather than a
  # hand-kept copy that could drift -- the same precedent as nixstorage's own
  # `checks/default.nix` composing the real nixiam flake for its reconciler
  # tests. Canonical sibling form: a `git+https` URL with `allRefs=1` and
  # `inputs.nixpkgs.follows`, exactly as `nixhost` below.
  inputs.nixstorage = {
    url = "git+https://git.corbet.ch/corbet-nix/nixstorage-corbet-ch.git";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  inputs.nixiam = {
    url = "git+https://git.corbet.ch/corbet-nix/nixiam-corbet-ch.git";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  # nixhost IS an input, for exactly one thing: `lib.probeFact`/`lib.collectProbes`
  # (git+https://git.corbet.ch/corbet-nix/nixhost-corbet-ch.git, `lib/facts.nix`) -- the shared, plain-function fix for
  # the cross-namespace defensive-read defect class this module's own `nixstorageCategoriesProbe`/
  # `nixiamPosixProbe`/`nixhostEnvironmentsProbe` all lean on (see nixhost's own `lib/facts.nix`
  # header). One recipe, not a second copy -- the same fix nixvault/nixnas apply to their own
  # shared f2fs catalogue. `probeFact`/`collectProbes` are closed over as plain function arguments
  # (below), never `_module.args` -- the same partially-applied-before-the-module-system-sees-it
  # pattern this family already uses for `nixfsCatalogue` (see infra's own flake.nix comment on
  # `mkNixnas` for that precedent) -- so a consumer importing `nixosModules.containers` sees an
  # ordinary module function and never needs to know `nixhost` exists. This is orthogonal to the
  # paragraph above: nixstorage/nixiam/nixhost's own DATA is still read defensively, with zero
  # flake dependency -- only the `probeFact`/`collectProbes` MECHANISM itself is consumed rather
  # than vendored.
  inputs.nixhost = {
    url = "git+https://git.corbet.ch/corbet-nix/nixhost-corbet-ch.git";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixhost,
      nixstorage,
      nixiam,
    }:
    let
      lib = nixpkgs.lib;
      # ONLY THE SYSTEM THESE CHECKS CAN GENUINELY BE EVALUATED ON. The eval tests build real
      # nixosSystem closures and the render tests read them back, which makes them
      # import-from-derivation: an aarch64 check needs an aarch64 builder, so declaring it
      # bought no coverage and made a strict all-systems flake check fail outright on any
      # ordinary runner.
      #
      # Keeping aarch64 and dropping --all-systems is the worse trade and the one this family
      # refuses: a bare flake check omits the systems it cannot evaluate and still exits 0, so
      # CI reports green having tested half of what the flake claims. Narrow the claim, keep the
      # check strict. The modules themselves are plain data and stay available to a consumer on
      # any system; only checks and formatter were ever system-scoped here.
      systems = [ "x86_64-linux" ];
      forAllSystems = f: lib.genAttrs systems f;
    in
    {
      # The LXC host stance: liblxc enabled, `lxcpath` declared, the upstream lxc.service
      # autostart pass wired up. See modules/lxc-host/default.nix's own SCOPE block.
      nixosModules.lxc-host = ./modules/lxc-host;

      # Container definitions, as data, rendered to a real liblxc `.config` document and kept
      # materialized at its lxcpath location. See modules/containers/default.nix's own SCOPE
      # block -- and its "ALWAYS COMPOSED WITH modules/lxc-host" assertion, which is why
      # `default` below imports both together.
      #
      # `probeFact`/`collectProbes` closed over here, before the module system ever sees the
      # result -- see the input comment above. The exported value is a plain module function
      # taking the usual `{ lib, config, pkgs, ... }`; nothing about consuming it changes.
      nixosModules.containers = import ./modules/containers {
        inherit (nixhost.lib) probeFact collectProbes;
      };

      nixosModules.default = {
        imports = [
          self.nixosModules.lxc-host
          self.nixosModules.containers
        ];
      };

      # The pure config-rendering function, exposed so a consumer can inspect or unit-test it
      # without composing a full NixOS system -- same reasoning nixvm exposes `lib.mkDomainXML`.
      lib.mkContainerConfig = (import ./lib/lxc-config.nix { inherit lib; }).mkContainerConfig;

      # Categories under a home directory inside a container, as `nixlxc.containers.<name>.mounts`
      # entries (see lib/lxc-config.nix).
      lib.lxcMounts = (import ./lib/lxc-config.nix { inherit lib; }).lxcMounts;

      checks = forAllSystems (
        system:
        import ./checks {
          pkgs = nixpkgs.legacyPackages.${system};
          inherit lib system;
          lxcHostModule = self.nixosModules.lxc-host;
          containersModule = self.nixosModules.containers;
          # The REAL sibling modules -- checks-only, never re-exported. See the
          # input comments above for why these are flake inputs all the same.
          deliveryModule = nixstorage.nixosModules.delivery;
          posixModule = nixiam.nixosModules.posix;
          nixhostModule = nixhost.nixosModules.nixhost;
          # Composed ONLY in the all-faithful fact-wiring fixture: the real nixhost
          # module mirrors `nixstorage.disks` for its own level-1 table, and a
          # delivery-only composition would leave that mirror warning.
          disksModule = nixstorage.nixosModules.disks;
        }
      );

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-rfc-style);
    };
}
