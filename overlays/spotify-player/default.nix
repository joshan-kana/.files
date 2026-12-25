_: {
  nixpkgs.overlays = [
    (_final: prev: {
      spotify-player = prev.spotify-player.overrideAttrs (
        finalAttrs: old: {
          version = "0.25.2";
          src = prev.fetchFromGitHub {
            owner = "aome510";
            repo = "spotify-player";
            tag = "v${finalAttrs.version}";
            hash = "sha256-Zbwrdhy+bHnAlxWvLiKFpO7ZLW4csRd2N0pKDe29hOc=";
          };
          cargoHash = "sha256-GI+HyeaMejlX8UeTWzJoC8el7CQJOi2/pb9HEccyels=";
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
