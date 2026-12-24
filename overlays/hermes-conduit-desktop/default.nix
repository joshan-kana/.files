_:
let
  release = {
    version = "1.2.4";
    hash = "sha256-6MzFO/N53ZTJyp21qXWf6pM+6nAZHLlPFNGWhhTTwAM=";
  };
  linuxPackages = {
    x86_64-linux = {
      asset = "Conduit-linux-x86_64.AppImage";
      hash = "sha256-eiSi+A3XbGiFAJRkrzr6aFHoNEwQlIO1Qv3eTWUbtJc=";
    };
    aarch64-linux = {
      asset = "Conduit-linux-arm64.AppImage";
      hash = "sha256-UH6JYSV+8RFMd6foir5DhC5F9mt0icQHx6XhKn1pxeo=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "hermes-conduit-desktop";
        homepage = "https://github.com/kaishi00/hermes-conduit-desktop";
        license = prev.lib.licenses.mit;
        system = prev.stdenv.hostPlatform.system;
        update = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/kaishi00/hermes-conduit-desktop";
          updateGithubReleases = true;
          updateFilename = "overlays/hermes-conduit-desktop/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        hermes-conduit-desktop = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname;
          appName = "Conduit.app";
          inherit homepage license;
          passthru = update;
          url =
            r:
            "https://github.com/kaishi00/hermes-conduit-desktop/releases/download/v${r.version}/Conduit-mac.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            hermes-conduit-desktop = prev.appimageTools.wrapType2 {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/kaishi00/hermes-conduit-desktop/releases/download/v${release.version}/${linuxPackages.${system}.asset}";
                hash = linuxPackages.${system}.hash;
              };
              passthru = update;
              meta = {
                inherit homepage license;
                platforms = [
                  "x86_64-linux"
                  "aarch64-linux"
                ];
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
