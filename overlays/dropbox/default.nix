_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        dropbox = import ../../lib/mac-app.nix { inherit prev; } {
          pname = "dropbox";
          release = {
            version = "281.4.5455";
            hash = "sha256-t+a78mV48M0WJzJS5t9UdGpFsoxR3z3FvKkJTVy291A=";
          };
          appName = "Dropbox.app";
          homepage = "https://dropbox.com/";
          license = prev.lib.licenses.unfree;
          passthru = rec {
            autoUpdate = true;
            updateUrl = "https://formulae.brew.sh/api/cask/dropbox.json";
            updateRegex = ''"version"\s*:\s*"([^"]+)"'';
            updateScript = [
              "${prev.python3}/bin/python3"
              "${../../scripts/update-version.py}"
              updateFilename
              prev.stdenv.hostPlatform.system
            ];
            updateFilename = "overlays/dropbox/default.nix";
          };
          url = r: "https://edge.dropboxstatic.com/dbx-releng/client/Dropbox%20${r.version}.arm64.dmg";
        };
      }
    )
  ];
}
