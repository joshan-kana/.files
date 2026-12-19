_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        qmk-toolbox =
          import ../../lib/mac-app.nix
            {
              inherit prev;
            }
            {
              release = {
                version = "0.5.0";
                hash = "sha256-Qd8FDSnh66MZGvrwCru9bNjM3FFxEe7YCGDI6nKvgkY=";
              };
              pname = "qmk-toolbox";
              appName = "QMK Toolbox.app";
              homepage = "https://github.com/qmk/qmk_toolbox";
              license = prev.lib.licenses.mit;
              passthru = {
                autoUpdate = true;
                updateUrl = "https://github.com/qmk/qmk_toolbox";
                updateGithubReleases = true;
                updateFilename = "overlays/qmk-toolbox/default.nix";
              };
              url =
                r: "https://github.com/qmk/qmk_toolbox/releases/download/${r.version}/qmk_toolbox-macOS.app.zip";
              unpacker = prev.unzip;
            };
      }
    )
  ];
}
