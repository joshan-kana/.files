{
  description = "Theme-selectable NixOS and Darwin configurations";

  outputs =
    { self }:
    let
      # Re-open the repository root from the same immutable source. Using the
      # source hash keeps this pure without a second flake input or lock file.
      rootFlake = builtins.getFlake "path:${toString ../..}?narHash=${self.narHash}";
    in
    {
      nixosConfigurations = rootFlake.lib.themedNixosConfigurations;
      darwinConfigurations = rootFlake.lib.themedDarwinConfigurations;
    };
}
