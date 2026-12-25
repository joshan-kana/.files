_: {
  nixpkgs.overlays = [
    (_final: prev: {
      spotify-player = prev.spotify-player.overrideAttrs (
        finalAttrs: old: {
          version = "0.26.0";
          src = prev.fetchFromGitHub {
            owner = "aome510";
            repo = "spotify-player";
            tag = "v${finalAttrs.version}";
            hash = "sha256-3MI/5I5c+IPY5KXkExjlNYjpeIvF08R4dgH1mg0NLl0=";
          };
          cargoHash = "sha256-ikE7Xh9nGfSnHpQ6Jlbgg7hfW+CL7sjiXwKH0HhAKB0=";
          buildInputs = (old.buildInputs or [ ]) ++ [ prev.aws-lc ];
          env = (old.env or { }) // {
            AWS_LC_SYS_USE_SYSTEM = "1";
            SSL_CERT_FILE = "${prev.cacert}/etc/ssl/certs/ca-bundle.crt";
          };
          patches = (old.patches or [ ]) ++ [
            ../../patches/spotify-player/mpris-prompt-state.patch
            ../../patches/spotify-player/mpris-seek-by.patch
          ];
          postPatch = (old.postPatch or "") + ''
            patch -d "$cargoDepsCopy"/*/souvlaki-0.9.3 -p1 < ${../../patches/spotify-player/souvlaki-mpris-drain.patch}
          '';
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        }
      );
    })
  ];
}
