{ pkgs, ... }:

{
  home = _: {
    home.packages = [ (import ./package.nix { inherit pkgs; }) ];
  };
}
