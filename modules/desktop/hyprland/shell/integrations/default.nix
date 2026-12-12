_:

builtins.mapAttrs (_: entry: entry.scope) (import ./registry.nix)
