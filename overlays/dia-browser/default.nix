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
                version = "1.63.0";
                build = "94068";
                hash = "sha256-0U9C351OwGABgH1ZWreXyfr9JRI0CWsNOqBri3aZf2U=";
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
