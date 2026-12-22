_: {
  nixpkgs.overlays = [
    (_final: prev: {
      spotify-player = prev.spotify-player.overrideAttrs (
        _finalAttrs: old: {
          patches = (old.patches or [ ]) ++ [
            ../../patches/spotify-player/mpris-prompt-state.patch
            ../../patches/spotify-player/mpris-seek-by.patch
          ];
          postPatch = (old.postPatch or "") + ''
            patch -d "$cargoDepsCopy"/*/souvlaki-0.8.3 -p1 < ${../../patches/spotify-player/souvlaki-mpris-drain.patch}
          '';
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        }
      );
    })
  ];
}
