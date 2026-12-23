_: {
  nixpkgs.overlays = [
    (final: _prev: {
      xytz =
        (final.callPackage
          "${(builtins.getFlake "github:xdagiz/xytz/050218d992cc2f65aa2b0afcb3b40e25ac0ba73a").outPath}/nix/package.nix"
          { }
        ).overrideAttrs
          (old: {
            patches = (old.patches or [ ]) ++ [
              ../../patches/xytz/prefer-hls-streams.patch
              ../../patches/xytz/status-bar-error-space.patch
            ];
            passthru = (old.passthru or { }) // {
              autoUpdate = false;
            };
          });
    })
  ];
}
