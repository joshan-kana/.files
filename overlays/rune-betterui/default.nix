_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "0.13.1";
      in
      {
        rune-betterui = prev.stdenvNoCC.mkDerivation {
          pname = "rune-betterui";
          inherit version;
          src = prev.fetchurl {
            url = "https://github.com/anak1n-twelf/rune-betterui/releases/download/v${version}/betterui-${version}.zip";
            hash = "sha256-lfB/r6MSz1jUXu2XPZxZQqIJksdOT6t9mMsZ2Th9wrk=";
          };
          nativeBuildInputs = [ prev.unzip ];
          sourceRoot = ".";
          dontBuild = true;
          installPhase = ''
            mkdir -p "$out"
            cp -r betterui "$out/"
          '';
          passthru = {
            autoUpdate = true;
            updateUrl = "https://github.com/anak1n-twelf/rune-betterui";
            updateGithubReleases = true;
            updateFilename = "overlays/rune-betterui/default.nix";
          };
          meta = {
            description = "Interactive native cards for OpenCode replies";
            homepage = "https://github.com/anak1n-twelf/rune-betterui";
            license = prev.lib.licenses.mit;
            platforms = prev.lib.platforms.all;
          };
        };
      }
    )
  ];
}
