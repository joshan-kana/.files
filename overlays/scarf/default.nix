_:
let
  release = {
    version = "3.10.1";
    hash = "sha256-wI/wHJwrsdLJamB4oWOpAmvU4E59hP4f62xdF/8yYaU=";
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
