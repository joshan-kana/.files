_:
let
  release = {
    version = "02.09.02.62";
    build = "20261124164959";
    hash = "sha256-vNi77EuV5nO62xVt5W/mqdhph0JafPfYmAd3E3OiAhM=";
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "bambu-studio";
        homepage = "https://github.com/bambulab/BambuStudio";
        license = prev.lib.licenses.agpl3Only;
        system = prev.stdenv.hostPlatform.system;
        passthru = rec {
          autoUpdate = true;
          updateUrl = "https://api.github.com/repos/bambulab/BambuStudio/releases/latest";
          updateRegex = ''"name"\s*:\s*"Bambu_Studio_mac-v(?P<version>[0-9.]+)-(?P<build>[0-9]+)\.dmg"'';
          updateFields = [ "build" ];
          updateGroup = pname;
          updateFilename = "overlays/bambu-studio/default.nix";
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            system
          ];
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        bambu-studio = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname;
          appName = "BambuStudio.app";
          inherit homepage license;
          unpacker = prev._7zz;
          inherit passthru;
          url =
            r:
            "https://github.com/bambulab/BambuStudio/releases/download/v${r.version}/Bambu_Studio_mac-v${r.version}-${r.build}.dmg";
        };
      }
      // prev.lib.optionalAttrs (system == "x86_64-linux") {
        bambu-studio = prev.appimageTools.wrapType2 {
          inherit pname;
          inherit (release) version;
          src = prev.fetchurl {
            url = "https://github.com/bambulab/BambuStudio/releases/download/v${release.version}/BambuStudio_ubu22-v${release.version}-${release.build}.AppImage";
            hash = "sha256-EyTlWqrJgF3AtIZn49qfeJoUncrdBO+M7yP+lFWDj+c=";
          };
          inherit passthru;
          meta = {
            inherit homepage license;
            platforms = [ "x86_64-linux" ];
            sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
          };
        };
      }
    )
  ];
}
