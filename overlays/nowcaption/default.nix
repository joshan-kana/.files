_:
let
  version = "1.2.33";
  linuxPackages = {
    aarch64-linux = {
      asset = "aarch64";
      hash = "sha256-PZgor/MH4N0RMA6ynWBnIHTsKcRy0u8egEetp5zgJ9Q=";
    };
    x86_64-linux = {
      asset = "x86_64";
      hash = "sha256-XkmOxEqxTF3EgzntPE6SeeA9l914W6A/0hWIUTAqJP8=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        system = prev.stdenv.hostPlatform.system;
      in
      prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages) {
        nowcaption =
          let
            src = prev.fetchurl {
              url = "https://github.com/Techlm77/NowCaption/releases/download/v${version}/NowCaption-${version}-${linuxPackages.${system}.asset}.AppImage";
              hash = linuxPackages.${system}.hash;
            };
            contents = prev.appimageTools.extract {
              pname = "nowcaption";
              inherit version src;
            };
          in
          prev.appimageTools.wrapType2 {
            pname = "nowcaption";
            inherit version src;
            extraInstallCommands = ''
              install -Dm644 ${contents}/usr/share/applications/io.github.Techlm77.NowCaption.desktop \
                "$out/share/applications/io.github.Techlm77.NowCaption.desktop"
              install -Dm644 ${contents}/io.github.Techlm77.NowCaption.svg \
                "$out/share/icons/hicolor/scalable/apps/io.github.Techlm77.NowCaption.svg"
            '';
            passthru = {
              autoUpdate = true;
              updateGroup = "nowcaption";
              updateUrl = "https://github.com/Techlm77/NowCaption";
              updateGithubReleases = true;
              updateRegex = "^v([0-9]+\\.[0-9]+\\.[0-9]+)$";
              updateFilename = "overlays/nowcaption/default.nix";
            };
            meta = {
              description = "Offline live captions for desktop audio and microphone";
              homepage = "https://github.com/Techlm77/NowCaption";
              license = prev.lib.licenses.mit;
              platforms = builtins.attrNames linuxPackages;
              mainProgram = "nowcaption";
              sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
            };
          };
      }
    )
  ];
}
