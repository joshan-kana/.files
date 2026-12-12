_: {
  nixpkgs.overlays = [
    (final: _prev: {
      yt-tui = final.buildGoModule rec {
        pname = "yt-tui";
        version = "0.8.7";

        src = final.fetchFromGitHub {
          owner = "nospor";
          repo = "yt-tui";
          rev = "v${version}";
          hash = "sha256-5cqlXFtA5+rITmEQ8Uyvr1KdZRm+mScOAF4dcnoos3I=";
        };
        vendorHash = "sha256-5/BqDP8b9XNqwbh/0d9Vsyi0lg8JmjcDk6CYkLdAXvM=";
        ldflags = [
          "-s"
          "-w"
          "-X main.version=${version}"
        ];
        patches = [
          ../../patches/yt-tui/field-editing.patch
          ../../patches/yt-tui/navigation.patch
          ../../patches/yt-tui/link-directions.patch
          ../../patches/yt-tui/keybindings.patch
          ../../patches/yt-tui/experience.patch
          ../../patches/yt-tui/runtime-correctness.patch
          ../../patches/yt-tui/interaction-workflows.patch
          ../../patches/yt-tui/api-safety.patch
          ../../patches/yt-tui/navigation-resilience.patch
          ../../patches/yt-tui/issue-list-pagination.patch
          ../../patches/yt-tui/issue-editor-recovery.patch
          ../../patches/yt-tui/issue-workspace.patch
        ];
        passthru = {
          autoUpdate = false;
          updateGithubReleases = true;
        };
        meta = {
          description = "Terminal interface for YouTrack";
          homepage = "https://github.com/nospor/yt-tui";
          license = final.lib.licenses.mit;
          mainProgram = "yt-tui";
          platforms = final.lib.platforms.unix;
        };
      };
    })
  ];
}
