_:
let
  release = {
    version = "1.20.0";
    hash = "sha256-ZKJk9LPzE/eTFw5lW8woMJZk7/EAW6gfa66sH7ET7Us=";
  };
  linuxPackages = {
    x86_64-linux = {
      asset = "x86_64";
      hash = "sha256-o2mV+BI0onSLBjYoXPcmrg+i2MB/NP4GrU+4nQsl24Y=";
    };
    aarch64-linux = {
      asset = "aarch64";
      hash = "sha256-uhKS8YcRd0+cZFQXB0SBRicuBbjjpjFvem0Wcr8iD78=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "cryptomator";
        homepage = "https://cryptomator.org";
        license = prev.lib.licenses.gpl3Only;
        system = prev.stdenv.hostPlatform.system;
        update = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/cryptomator/cryptomator";
          updateGithubReleases = true;
          updateFilename = "overlays/cryptomator/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        cryptomator = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname;
          appName = "Cryptomator.app";
          inherit homepage license;
          passthru = update;
          url =
            r:
            "https://github.com/cryptomator/cryptomator/releases/download/${r.version}/Cryptomator-${r.version}-arm64.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            cryptomator = prev.appimageTools.wrapType2 {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/cryptomator/cryptomator/releases/download/${release.version}/cryptomator-${release.version}-${linuxPackages.${system}.asset}.AppImage";
                hash = linuxPackages.${system}.hash;
              };
              passthru = update;
              meta = {
                inherit homepage license;
                platforms = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                mainProgram = "cryptomator";
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
