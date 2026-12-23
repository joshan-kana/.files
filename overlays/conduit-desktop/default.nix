_:
let
  release = {
    version = "0.2.3";
    hash = "sha256-zejMPelE2Dn6Aoe6keHgkdo+Np/8UPavzcUc6nBu+x0=";
  };
  debRevision = "1";
  linuxPackages = {
    x86_64-linux = {
      debArch = "amd64";
      hash = "sha256-SKGtQW48s1u/oSzBzzsK2i3cPfXzJGO9PZKyRT4OzT0=";
    };
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "conduit-desktop";
        homepage = "https://github.com/cogwheel0/conduit";
        license = prev.lib.licenses.gpl3Only;
        system = prev.stdenv.hostPlatform.system;
        update = {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://github.com/cogwheel0/conduit";
          updateGithubReleases = true;
          updateRegex = "desktop-v(?P<version>[0-9.]+)";
          updateFilename = "overlays/conduit-desktop/default.nix";
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        conduit-desktop = import ../../lib/mac-app.nix { inherit prev; } {
          inherit release;
          inherit pname homepage license;
          appName = "Conduit.app";
          installName = "Conduit Desktop.app";
          passthru = update;
          url =
            r:
            "https://github.com/cogwheel0/conduit/releases/download/desktop-v${r.version}/Conduit-${r.version}.dmg";
        };
      }
      //
        prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isLinux && builtins.hasAttr system linuxPackages)
          {
            conduit-desktop = prev.stdenv.mkDerivation {
              inherit pname;
              inherit (release) version;
              src = prev.fetchurl {
                url = "https://github.com/cogwheel0/conduit/releases/download/desktop-v${release.version}/conduit-desktop_${release.version}-${debRevision}_${
                  linuxPackages.${system}.debArch
                }.deb";
                hash = linuxPackages.${system}.hash;
              };
              sourceRoot = ".";
              nativeBuildInputs = with prev; [
                autoPatchelfHook
                dpkg
                wrapGAppsHook3
              ];
              buildInputs = with prev; [
                glib
                gsettings-desktop-schemas
                gtk3
                libGL
                libsoup_3
                libxcb
                libxkbcommon
                stdenv.cc.cc.lib
                vulkan-loader
                webkitgtk_4_1
              ];
              unpackPhase = ''
                runHook preUnpack
                dpkg-deb -x "$src" .
                runHook postUnpack
              '';
              installPhase = ''
                runHook preInstall
                mkdir -p "$out/lib/conduit" "$out/bin" "$out/share"
                cp -a usr/lib/conduit/. "$out/lib/conduit/"
                ln -s ../lib/conduit/conduit-desktop "$out/bin/conduit-desktop"
                cp -a usr/share/applications usr/share/icons "$out/share/"
                substituteInPlace "$out/share/applications/conduit-desktop.desktop" \
                  --replace-fail "/usr/bin/conduit-desktop" "$out/bin/conduit-desktop"
                runHook postInstall
              '';
              passthru = update;
              meta = {
                inherit homepage license;
                description = "Native desktop client for Open WebUI, model endpoints and self-hosted agents";
                platforms = builtins.attrNames linuxPackages;
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
