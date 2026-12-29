# Temporary: Zig 0.15/0.16 fail to build on Darwin with Clang 23 until the upstream fix
# (https://github.com/NixOS/nixpkgs/commit/df2d8721f4) reaches nixos-unstable.
# Remove this overlay and its registration once the locked nixpkgs includes that fix.
_final: prev:
let
  patch =
    pkg:
    pkg.overrideAttrs (old: {
      cmakeFlags = (old.cmakeFlags or [ ]) ++ [
        (prev.lib.cmakeFeature "CMAKE_C_FLAGS" "-Wno-error=incompatible-pointer-types")
      ];
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
      };
    });
in
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  zig_0_15 = patch prev.zig_0_15;
  zig_0_16 = patch prev.zig_0_16;
}
