_:
let
  release = {
    version = "3.2.8";
    hash = "sha256-BkBKN1EGt2E7o6FMfY2afL4YubnisgULty8xYsvPw5U=";
  };
  linuxPackages = {
    x86_64-linux = {
      asset = "x86_64";
      hash = "sha256-i0PcI+WKG2as6d1tTV9+hTLzOY5hCflaHsC2rQNqolA=";
    };
    aarch64-linux = {
      asset = "aarch64";
      hash = "sha256-P9YdvEC3YPeAb/wEwp3A2TAht5m50OaXdXHEQl0DI7A=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "gimp";
        homepage = "https://www.gimp.org";
        license = prev.lib.licenses.gpl3Plus;
        system = prev.stdenv.hostPlatform.system;
        passthru = rec {
          autoUpdate = true;
          updateUrl = "https://formulae.brew.sh/api/cask/gimp.json";
          updateRegex = ''"version"\s*:\s*"([^"]+)"'';
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            system
          ];
          updateGroup = pname;
          updateFilename = "overlays/gimp/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        gimp = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname;
          appName = "GIMP.app";
          inherit homepage license;
          unpacker = prev._7zz;
          unpackCmd = ''
            7zz x -sns- -snld20 -y "$curSrc"
          '';
          inherit passthru;
          url =
            r:
            "https://download.gimp.org/gimp/v${prev.lib.versions.majorMinor r.version}/macos/gimp-${r.version}-arm64.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            gimp = prev.appimageTools.wrapType2 {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://download.gimp.org/gimp/v${prev.lib.versions.majorMinor release.version}/linux/GIMP-${release.version}-${linuxPackages.${system}.asset}.AppImage";
                hash = linuxPackages.${system}.hash;
              };
              inherit passthru;
              meta = {
                inherit homepage license;
                platforms = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
