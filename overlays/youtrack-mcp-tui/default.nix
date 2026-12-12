_: {
  nixpkgs.overlays = [
    (final: _prev: {
      youtrack-mcp-tui = final.buildNpmPackage {
        pname = "youtrack-mcp-tui";
        version = "0.3.1";

        src = final.fetchFromGitHub {
          owner = "srsatt";
          repo = "youtrack-tui";
          rev = "b37da4463bcf036675ae0573a05ea8062f58fea1";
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
          runHook postCheck
        '';
        patches = [
          ../../patches/youtrack-mcp-tui/schema.patch
          ../../patches/youtrack-mcp-tui/ux.patch
        ];
        postPatch = ''
          cp ${./package-lock.json} package-lock.json
        '';
        installPhase = ''
          runHook preInstall
          install -Dm755 dist/youtrack "$out/bin/youtrack-mcp"
          runHook postInstall
        '';
        passthru.autoUpdate = false;
        meta = {
          description = "Schema-aware terminal client for YouTrack";
          homepage = "https://github.com/srsatt/youtrack-tui";
          license = final.lib.licenses.mit;
          mainProgram = "youtrack-mcp";
          platforms = final.lib.platforms.unix;
        };
      };
    })
  ];
}
