_:
let
  release = {
    version = "0.7.0";
    hash = "sha256-9PugraK9MbJka1dGYTv/5t0eFuMqlAGNLnHiAQBsCqQ=";
  };
in
{
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        pname = "clawclientx";
        homepage = "https://clawclientx.app/";
        license = prev.lib.licenses.unfree;
        system = prev.stdenv.hostPlatform.system;
        passthru = rec {
          autoUpdate = true;
          updateGroup = pname;
          updateFilename = "overlays/clawclientx/default.nix";
          updateUrl = "https://clawclientx.app/dl/VERSION.txt";
          updateRegex = "v(?P<version>[0-9.]+)";
          updateScript = [
            "${prev.python3}/bin/python3"
            "${../../scripts/update-version.py}"
            updateFilename
            system
          ];
        };
      in
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        clawclientx = import ../../lib/mac-app.nix { inherit prev; } {
          inherit
            release
            pname
            homepage
            license
            passthru
            ;
          appName = "ClawClientX.app";
          url = _: "https://clawclientx.app/dl/ClawClientX-universal.dmg";
        };
      }
    )
  ];
}
