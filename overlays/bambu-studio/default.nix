_:
let
  release = {
    version = "02.09.02.65";
    macBuild = "20261207204539";
    linuxBuild = "20261208150728";
    hash = "sha256-nnt5o/ePoVE/yVIdtfjTi42WFAZgsxjN/peN9T4C8cg=";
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
          updateRegex = [
            ''"name"\s*:\s*"Bambu_Studio_(?:mac-)?v(?P<version>[0-9.]+)-(?P<macBuild>[0-9]+)\.dmg"''
            ''"name"\s*:\s*"BambuStudio_(?:ubu22|ubuntu22\.04)-v(?P<version>[0-9.]+)-(?P<linuxBuild>[0-9]+)\.AppImage"''
          ];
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
            "https://github.com/bambulab/BambuStudio/releases/download/v${r.version}/Bambu_Studio_v${r.version}-${r.macBuild}.dmg";
        };
      }
      // prev.lib.optionalAttrs (system == "x86_64-linux") {
        bambu-studio = prev.appimageTools.wrapType2 {
          inherit pname;
          inherit (release) version;
          src = prev.fetchurl {
            url = "https://github.com/bambulab/BambuStudio/releases/download/v${release.version}/BambuStudio_ubuntu22.04-v${release.version}-${release.linuxBuild}.AppImage";
            hash = "sha256-MkwlyDJWF375F8x66syrVk6bZpqnTSMpc6/9x+6O8Jk=";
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
