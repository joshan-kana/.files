_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs (prev.stdenv.hostPlatform.isDarwin && prev.stdenv.hostPlatform.isAarch64) {
        blender =
          (import ../../lib/mac-app.nix { inherit prev; } {
            release = {
              version = "5.3.1";
              hash = "sha256-BgM/i1eofcKc2TrQBGy5uKq/3MfwNBS/MdZSZw2nKI8=";
            };
            pname = "blender";
            appName = "Blender.app";
            homepage = "https://www.blender.org/";
            license = prev.lib.licenses.gpl2Plus;
            passthru = rec {
              autoUpdate = true;
              updateUrl = "https://formulae.brew.sh/api/cask/blender.json";
              updateRegex = ''"version"\s*:\s*"([^"]+)"'';
              updateScript = [
                "${prev.python3}/bin/python3"
                "${../../scripts/update-version.py}"
                updateFilename
                prev.stdenv.hostPlatform.system
              ];
              updateFilename = "overlays/blender/default.nix";
            };
            url =
              r:
              "https://download.blender.org/release/Blender${prev.lib.versions.majorMinor r.version}/blender-${r.version}-macos-arm64.dmg";
            unpacker = prev._7zz;
          }).overrideAttrs
            (old: {
              postInstall = (old.postInstall or "") + ''
                # Replace the generic app launcher with the bundled CLI executable.
                printf '#!/bin/sh\nexec "%s/Applications/Blender.app/Contents/MacOS/Blender" "$@"\n' "$out" > "$out/bin/blender"
                chmod +x "$out/bin/blender"
              '';
              meta = old.meta // {
                description = "Free and open source 3D creation suite";
                mainProgram = "blender";
              };
            });
      }
    )
  ];
}
