{
  lib,
  pkgs,
  scopes,
}:

lib.concatLists (
  lib.mapAttrsToList (
    name: entry: lib.optional scopes.${name}.enable (entry.palette { inherit lib pkgs; })
  ) (import ./registry.nix)
)
