# Temporary: prusa-slicer 2.9.8 fails to build with Clang 23 until the upstream fix
# (https://github.com/NixOS/nixpkgs/commit/6c25eb6797) reaches nixos-unstable.
# Remove this overlay and its import once the locked nixpkgs includes that fix.
_final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  prusa-slicer = prev.prusa-slicer.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ../../patches/prusaslicer/fix-clang-warnings.patch
    ];
    passthru = (old.passthru or { }) // {
      autoUpdate = false;
    };
  });
}
