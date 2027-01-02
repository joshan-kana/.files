_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
        bottles = prev.bottles.override (
          prev.lib.optionalAttrs prev.stdenv.hostPlatform.isAarch64 {
            bottles-unwrapped = prev.bottles-unwrapped.override {
              umu-launcher = prev.umu-launcher-unwrapped;
            };
          }
        );
      }
    )
  ];
}
