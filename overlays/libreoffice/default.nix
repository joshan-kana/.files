_:
let
  release = {
    version = "26.8.3.1";
    hash = "sha256-3pQyA3leUFd4X2VRUGPi2162Cwu22OJTT+xZ5cxfuYg=";
  };
  linuxHashes = {
    aarch64-linux = "sha256-QaCcHh8Re9pd6ELq6W9VjN4tDaQx2pAkc3iksHG5is0=";
    x86_64-linux = "sha256-QyydpQxYjL9pyfGNIPfoZJfLL1TkeO49v70Mt039iZM=";
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "libreoffice";
        inherit (release) version;
        officeDirectory = "libreoffice${prev.lib.versions.majorMinor version}";
        system = prev.stdenv.hostPlatform.system;
        homepage = "https://www.libreoffice.org";
        license = prev.lib.licenses.mpl20;
        passthru = rec {
          autoUpdate = true;
          updateGroup = pname;
          updateUrl = "https://downloadarchive.documentfoundation.org/libreoffice/old/";
          updateRegex = ''href="(?P<version>[0-9]+(?:\.[0-9]+){3})/"'';
          updateSelectLatest = true;
          updateFilename = "overlays/libreoffice/default.nix";
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            system
          ];
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        libreoffice = import ../../lib/mac-app.nix { inherit prev; } {
          inherit
            release
            pname
            homepage
            license
            passthru
            ;
          appName = "LibreOffice.app";
          unpacker = prev._7zz;
          url =
            r:
            "https://downloadarchive.documentfoundation.org/libreoffice/old/${r.version}/mac/${
              if prev.stdenv.hostPlatform.isAarch64 then "aarch64" else "x86_64"
            }/LibreOffice_${r.version}_MacOS_${
              if prev.stdenv.hostPlatform.isAarch64 then "aarch64" else "x86-64"
            }.dmg";
        };
      }
      //
        prev.lib.optionalAttrs
          (builtins.elem system [
            "aarch64-linux"
            "x86_64-linux"
          ])
          {
            # Gotenberg needs the upstream unwrapped layout for headless conversion.
            libreoffice-unwrapped = prev.libreoffice-stable.unwrapped;

            libreoffice = prev.stdenv.mkDerivation {
              inherit pname version passthru;

              src = prev.fetchurl {
                url = "https://downloadarchive.documentfoundation.org/libreoffice/old/${version}/rpm/${
                  if system == "aarch64-linux" then "aarch64" else "x86_64"
                }/LibreOffice_${version}_Linux_${
                  if system == "aarch64-linux" then "aarch64" else "x86-64"
                }_rpm.tar.gz";
                hash = linuxHashes.${system};
              };

              sourceRoot = ".";
              nativeBuildInputs = with prev; [
                libarchive
                autoPatchelfHook
              ];
              buildInputs = with prev; [
                alsa-lib
                cairo
                cups
                dbus
                e2fsprogs
                fontconfig
                freetype
                glib
                gtk3
                gtk4
                libGL
                libICE
                libSM
                libX11
                libXcursor
                libXext
                libXi
                libXinerama
                libXrandr
                libXrender
                libXt
                libkrb5
                qt6.qtbase
                qt6.qtmultimedia
                libxcb
                nss
                nspr
                pango
                stdenv.cc.cc.lib
                zlib
              ];

              dontConfigure = true;
              dontBuild = true;
              dontStrip = true;
              dontWrapQtApps = true;
              autoPatchelfIgnoreMissingDeps = [ "libjawt.so" ];
              doInstallCheck = true;

              installPhase = ''
                runHook preInstall

                mkdir -p "$out"
                for rpm in */RPMS/*.rpm; do
                  bsdtar -xf "$rpm" -C "$out"
                done

                mv "$out/usr/share" "$out/share"
                mv "$out/usr/bin" "$out/bin"
                rm -r "$out/usr"

                # Upstream's integration RPM uses /opt symlinks outside the Nix store.
                while IFS= read -r -d "" link; do
                  target="$(readlink "$link")"
                  ln -sfn "$out$target" "$link"
                done < <(find "$out" -type l -lname '/opt/${officeDirectory}/*' -print0)

                # Qt 5 and KDE Frameworks 5 plugins target obsolete libraries.
                rm -f "$out/opt/${officeDirectory}/program/"{libkf5be1lo.so,libvclplug_gtk3_kde5lo.so,libvclplug_kf5lo.so,libvclplug_qt5lo.so,lo_kde5filepicker}

                ln -s ${officeDirectory} "$out/bin/libreoffice"
                addAutoPatchelfSearchPath "$out/opt/${officeDirectory}/program"

                runHook postInstall
              '';

              installCheckPhase = ''
                "$out/bin/libreoffice" --headless --version
                test -f "$out/share/applications/${officeDirectory}-writer.desktop"
                printf 'LibreOffice package test\n' > "$TMPDIR/sample.txt"
                "$out/bin/libreoffice" -env:UserInstallation=file://"$TMPDIR/profile" \
                  --headless --convert-to pdf --outdir "$TMPDIR" "$TMPDIR/sample.txt"
                test -s "$TMPDIR/sample.pdf"
                test "$(head -c 4 "$TMPDIR/sample.pdf")" = '%PDF'
              '';

              meta = {
                inherit homepage license;
                description = "Office productivity suite";
                platforms = [
                  "aarch64-linux"
                  "x86_64-linux"
                ];
                mainProgram = pname;
                sourceProvenance = [ prev.lib.sourceTypes.binaryNativeCode ];
              };
            };
          }
    )
  ];
}
