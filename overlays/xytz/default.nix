_:
let
  version = "0.9.4-unstable-2027-01-01";
  rev = "e6f656f00c11920ab18f71dc6f669ff97019722a";
in
{
  nixpkgs.overlays = [
    (_final: prev: {
      xytz = prev.buildGo126Module {
        pname = "xytz";
        inherit version;
        src = prev.fetchFromGitHub {
          owner = "xdagiz";
          repo = "xytz";
          inherit rev;
          hash = "sha256-0PkgLWh0Hh9SiSp30tnddq+Ia9PM8oY9tJMxQufu0lI=";
        };
        vendorHash = "sha256-4JEbi+5OO5UPRWrGgKavwGWF48/kPUEUQDd2t2f/24w=";
        doCheck = false;
        nativeBuildInputs = [ prev.makeWrapper ];
        postInstall = ''
          wrapProgram "$out/bin/xytz" \
            --prefix PATH : ${
              prev.lib.makeBinPath [
                prev.yt-dlp
                prev.ffmpeg
                prev.mpv
              ]
            }
        '';
        patches = [
          ../../patches/xytz/prefer-hls-streams.patch
          ../../patches/xytz/status-bar-error-space.patch
        ];
        passthru = {
          autoUpdate = false;
          updateMode = "branch=main";
          updateUrl = "https://github.com/xdagiz/xytz";
          updateFilename = "overlays/xytz/default.nix";
        };
        meta = {
          description = "a beautiful TUI YouTube Downloader";
          homepage = "https://github.com/xdagiz/xytz";
          license = prev.lib.licenses.mit;
          mainProgram = "xytz";
        };
      };
    })
  ];
}
