_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        libreoffice = import ../../lib/mac-app.nix { inherit prev; } {
          release = {
            version = "26.8.3.1";
            hash = "sha256-3pQyA3leUFd4X2VRUGPi2162Cwu22OJTT+xZ5cxfuYg=";
          };
          pname = "libreoffice";
          appName = "LibreOffice.app";
          homepage = "https://www.libreoffice.org";
          license = prev.lib.licenses.mpl20;
          unpacker = prev._7zz;
          passthru = rec {
            autoUpdate = true;
            updateUrl = "https://downloadarchive.documentfoundation.org/libreoffice/old/";
            updateRegex = ''href="(?P<version>[0-9]+(?:\.[0-9]+){3})/"'';
            updateSelectLatest = true;
            updateScript = [
              "${prev.python3}/bin/python3"
              "${../../scripts/update-version.py}"
              updateFilename
              prev.stdenv.hostPlatform.system
            ];
            updateFilename = "overlays/libreoffice/default.nix";
          };
          url =
            r:
            "https://downloadarchive.documentfoundation.org/libreoffice/old/${r.version}/mac/${
              if prev.stdenv.hostPlatform.isAarch64 then "aarch64" else "x86_64"
            }/LibreOffice_${r.version}_MacOS_${
              if prev.stdenv.hostPlatform.isAarch64 then "aarch64" else "x86-64"
            }.dmg";
        };
      }
    )
  ];
}
