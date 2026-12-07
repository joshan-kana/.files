_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        arc =
          import ../../lib/mac-app.nix
            {
              inherit prev;
            }
            {
              release = {
                version = "1.176.1";
                build = "92241";
                hash = "sha256-Wm56DLPjal0fL0SorIzud10UGa8M+ifwyOOnTf+wuzA=";
              };
              pname = "arc";
              appName = "Arc.app";
              homepage = "https://arc.net";
              license = prev.lib.licenses.unfree;
              passthru = rec {
                autoUpdate = true;
                updateUrl = "https://formulae.brew.sh/api/cask/arc.json";
                updateRegex = ''"version"\s*:\s*"(?P<version>[0-9.]+),(?P<build>[0-9]+)"'';
                updateFilename = "overlays/arc/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              url = r: "https://releases.arc.net/release/Arc-${r.version}-${r.build}.zip";
              unpacker = prev.unzip;
            };
      }
    )
  ];
}
