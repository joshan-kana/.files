_:
let
  release = {
    version = "0.1.4";
    hash = "sha256-kSZQE0Vcxpn5StxNj5EWfKQRp3D/iOHgeSwZtQwrSvM=";
  };
  linuxPackages = {
    x86_64-linux = {
      asset = "x86_64";
      hash = "sha256-roZeJRV5GDsb9jhaOgeFXtBtmiRF5YRTeIFD2l1h+ag=";
    };
    aarch64-linux = {
      asset = "arm64";
      hash = "sha256-shYrE1dr9PInvF+DEXLJKueWisCI0q6o+uS5F3s7ZJQ=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "open-webui-desktop";
        homepage = "https://openwebui.com/";
        license = prev.lib.licenses.mit;
        system = prev.stdenv.hostPlatform.system;
        passthru = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/open-webui/desktop";
          updateGithubReleases = true;
          updateFilename = "overlays/open-webui-desktop/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        open-webui-desktop = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release passthru;
          inherit pname;
          appName = "Open WebUI.app";
          inherit homepage license;
          url =
            r: "https://github.com/open-webui/desktop/releases/download/v${r.version}/open-webui-arm64.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            open-webui-desktop = prev.appimageTools.wrapType2 {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/open-webui/desktop/releases/download/v${release.version}/open-webui_${linuxPackages.${system}.asset}.AppImage";
                hash = linuxPackages.${system}.hash;
              };
              inherit passthru;
              meta = {
                inherit homepage license;
                platforms = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                mainProgram = "open-webui-desktop";
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
