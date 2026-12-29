{ inputs, ... }:
{
  nixpkgs.overlays = [ (import ./temporary.nix { inherit inputs; }) ];
}
