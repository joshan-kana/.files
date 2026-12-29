_:
let
  release = {
    version = "3.11.0";
    hash = "sha256-8ZZ5gVBQ4p9j8+6y04I0WvI02wgC6hLYveU04uY3AW4=";
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        scarf =
          (import ../../lib/mac-app.nix { inherit prev; } {
            inherit release;
            pname = "scarf";
            appName = "scarf.app";
            homepage = "https://github.com/awizemann/scarf";
            license = prev.lib.licenses.mit;
            unpacker = prev.unzip;
            passthru = {
              autoUpdate = true;
              updateGroup = "scarf";
              updateUrl = "https://github.com/awizemann/scarf";
              updateGithubReleases = true;
              updateFilename = "overlays/scarf/default.nix";
            };
            url =
              r:
              "https://github.com/awizemann/scarf/releases/download/v${r.version}/Scarf-v${r.version}-Universal.zip";
          }).overrideAttrs
            (old: {
              # unzip extracts macOS AppleDouble sidecars that break the bundle signature.
              installPhase = (old.installPhase or "") + ''
                find "$out/Applications/scarf.app" -name '._*' -delete
              '';
            });
      }
    )
  ];
}
