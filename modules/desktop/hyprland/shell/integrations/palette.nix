{
  lib,
  pkgs,
  scopes,
}:

lib.optional scopes.bitwarden.enable (import ./bitwarden/palette.nix { inherit lib pkgs; })
