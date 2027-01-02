_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "1.4.0";
        rev = "d03e252e8e5a3f6d0ab5816e1023a74f5b91f2e5";
        src = prev.fetchFromGitHub {
          owner = "NousResearch";
          repo = "hermes-official-plugins";
          inherit rev;
          hash = "sha256-CZZDImBkut3C5E/v3IHVW2kt6IZhmjiCUqLmn3FKMyE=";
        };
      in
      {
        advanced-delegation =
          prev.runCommand "advanced-delegation-${version}"
            {
              inherit src version;
              dontUnpack = true;
              passthru = rec {
                autoUpdate = true;
                updateUrl = "https://github.com/NousResearch/hermes-official-plugins";
                updateRegex = ''(?m)^version:\s*(?P<version>[0-9.]+)$'';
                updateBranch = "main";
                updateVersionFile = "advanced-delegation/plugin.yaml";
                updateFilename = "overlays/advanced-delegation/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              meta = {
                description = "Hermes Advanced Delegation plugin";
                homepage = "https://github.com/NousResearch/hermes-official-plugins/tree/main/advanced-delegation";
                license = prev.lib.licenses.mit;
              };
            }
            ''
              mkdir -p "$out"
              cp -r ${src}/advanced-delegation/. "$out/"
            '';
      }
    )
  ];
}
