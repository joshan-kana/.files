_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        ice-bar = import ../../lib/mac-app.nix { inherit prev; } {
          release = {
            version = "0.11.13-dev.2";
            hash = "sha256-wbuqcfYev+Xuko95CvYJY6nyAjZNY/eNLGs+xRBc9KA=";
          };
          pname = "ice-bar";
          appName = "Ice.app";
          homepage = "https://icemenubar.app/";
          license = prev.lib.licenses.mit;
          unpacker = prev.unzip;
          passthru = rec {
            autoUpdate = true;
            updateMode = "unstable";
            updateUrl = "https://github.com/jordanbaird/Ice";
            updateGithubReleases = true;
            updateFilename = "overlays/ice-bar/default.nix";
          };
          url = r: "https://github.com/jordanbaird/Ice/releases/download/${r.version}/Ice.zip";
        };
      }
    )
  ];
}
