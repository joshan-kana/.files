_: {
  nixpkgs.overlays = [
    (final: _prev: {
      youtrack-tui = final.buildNpmPackage rec {
        pname = "youtrack-tui";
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
        preBuild = ''
          patch -d node_modules/mcp-app-generator -p1 < ${../../patches/youtrack-tui/generator-ui.patch}
        '';
        doCheck = true;
        checkPhase = ''
          runHook preCheck
          bun run check
          bun run validate
          runHook postCheck
        '';
        patches = [
          ../../patches/youtrack-tui/schema.patch
          ../../patches/youtrack-tui/ux.patch
          ../../patches/youtrack-tui/npm-lock.patch
          ../../patches/youtrack-tui/link-directions.patch
        ];
        installPhase = ''
          runHook preInstall
          install -Dm755 dist/youtrack "$out/bin/youtrack"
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
          mainProgram = "youtrack";
          platforms = final.bun.meta.platforms;
        };
      };
    })
  ];
}
