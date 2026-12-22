_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        dia-browser =
          import ../../lib/mac-app.nix
            {
              inherit prev;
            }
            {
              release = {
                version = "1.62.2";
                build = "93918";
                hash = "sha256-VXHyh5Y1iOs9ZwmUIsEd6du54YcnYGG6B7v4ZyDJwu0=";
              };
              pname = "dia-browser";
              appName = "Dia.app";
              homepage = "https://www.diabrowser.com";
              license = prev.lib.licenses.unfree;
              passthru = rec {
                autoUpdate = true;
                updateUrl = "https://formulae.brew.sh/api/cask/thebrowsercompany-dia.json";
                updateRegex = ''"version"\s*:\s*"(?P<version>[0-9.]+),(?P<build>[0-9]+)"'';
                updateFilename = "overlays/dia-browser/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              url = r: "https://releases.diabrowser.com/release/Dia-${r.version}-${r.build}.zip";
              unpacker = prev.unzip;
            };
      }
    )
  ];
}
