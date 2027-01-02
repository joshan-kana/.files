_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "0.4.1";
        rev = "d03e252e8e5a3f6d0ab5816e1023a74f5b91f2e5";
        src = prev.fetchFromGitHub {
          owner = "NousResearch";
          repo = "hermes-official-plugins";
          inherit rev;
          hash = "sha256-CZZDImBkut3C5E/v3IHVW2kt6IZhmjiCUqLmn3FKMyE=";
        };
      in
      {
        hermes-blender =
          prev.runCommand "hermes-blender-${version}"
            {
              inherit src version;
              dontUnpack = true;
              passthru = rec {
                autoUpdate = true;
                updateUrl = "https://github.com/NousResearch/hermes-official-plugins";
                updateRegex = ''(?m)^\s*"version":\s*"(?P<version>[0-9.]+)"'';
                updateBranch = "main";
                updateVersionFile = "blender/plugin.json";
                updateFilename = "overlays/hermes-blender/default.nix";
                updateScript = [
                  "${prev.python3}/bin/python3"
                  "${../../scripts/update-version.py}"
                  updateFilename
                  prev.stdenv.hostPlatform.system
                ];
              };
              meta = {
                description = "Hermes Blender Lab MCP server and workflow skill plugin";
                homepage = "https://github.com/NousResearch/hermes-official-plugins/tree/main/blender";
                license = prev.lib.licenses.mit;
              };
            }
            ''
              mkdir -p "$out"
              cp -r ${src}/blender/. "$out/"
            '';
      }
    )
  ];
}
