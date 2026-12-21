# SPDX-License-Identifier: MIT OR Apache-2.0
# modules/containers/container-options.nix
#
# Part of modules/containers (imported by ./default.nix): the entire option inventory,
# assembled from concept files -- ./idmap-options.nix (`idmapType`), ./identity-options.nix
# (`rootfs.path`, `initCmd`, `deliver`, `idmap`, `autostart`), ./confinement-options.nix
# (everything else) -- merged here in the original declaration order. No option was added,
# removed, renamed, retyped, or re-defaulted in the moves; the `checks` hardware fixture
# sets every one of them, so any drift fails `nix flake check` by name.

{ lib }:

let
  idmapOptions = import ./idmap-options.nix { inherit lib; };
  inherit (idmapOptions) idmapType;

  identityOptions = import ./identity-options.nix { inherit lib idmapType; };

  confinementOptions = import ./confinement-options.nix { inherit lib; };

  serviceOptions = import ./service-options.nix { inherit lib; };

  containerType = lib.types.submodule {
    options = identityOptions // confinementOptions // serviceOptions;
  };
in
{
  inherit idmapType containerType;
}
