_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        # The native desktop plugin uses Hyprland's internal renderer API.
        # Advance this pin only after building and testing both together.
        hyprland =
          (builtins.getFlake "github:NixOS/nixpkgs/a349d4b3ce421fa2a68b233bf13609665ebf0884")
          .legacyPackages.${prev.stdenv.hostPlatform.system}.hyprland;
      }
    )
  ];
}
