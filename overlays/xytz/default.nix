_:
let
  version = "0.9.4-unstable-2026-12-29";
  rev = "5a05bbd77950880884f8e903ad4d2c7755b8a139";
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
          hash = "sha256-Xhq/0usitg+SPKqIbZjFBYt0p/wYMc9yJU+9D7H7sVQ=";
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
