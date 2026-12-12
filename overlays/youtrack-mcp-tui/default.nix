_: {
  nixpkgs.overlays = [
    (final: _prev: {
      youtrack-mcp-tui = final.buildNpmPackage rec {
        pname = "youtrack-mcp-tui";
        version = "0.3.1";

        src = final.fetchFromGitHub {
          owner = "srsatt";
          repo = "youtrack-tui";
          rev = "v${version}";
          hash = "sha256-9wEDIpvsIBhSppsSH7kZhfihNmQg0Upzl53rc+2i/SI=";
        };
        npmDepsHash = "sha256-rkTiQJwCuaXojB4kLC/H5d7Osol4snM8xcatMp56F6Q=";
        forceGitDeps = true;
        makeCacheWritable = true;
        npmBuildScript = "build";
        nativeBuildInputs = [ final.bun ];
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          bun run check
          bun run validate
          runHook postCheck
        '';
        patches = [
          ../../patches/youtrack-mcp-tui/schema.patch
          ../../patches/youtrack-mcp-tui/ux.patch
          ../../patches/youtrack-mcp-tui/npm-lock.patch
        ];
        installPhase = ''
          runHook preInstall
          install -Dm755 dist/youtrack "$out/bin/youtrack-mcp"
          runHook postInstall
        '';
        passthru = {
          autoUpdate = false;
          updateGithubReleases = true;
        };
        meta = {
          description = "Schema-aware terminal client for YouTrack";
          homepage = "https://github.com/srsatt/youtrack-tui";
          license = final.lib.licenses.mit;
          mainProgram = "youtrack-mcp";
          platforms = final.bun.meta.platforms;
        };
      };
    })
  ];
}
