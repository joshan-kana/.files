builtins.foldl' (bindings: entry: bindings // (entry.keybindings or { })) { } (
  builtins.attrValues (import ./registry.nix)
)
