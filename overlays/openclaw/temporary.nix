# Temporary: carry upstream OpenClaw fixes ahead of the pinned nix-openclaw package.
# Remove this overlay and its import from default.nix once the pinned nix-openclaw package
# includes the worked-fold fix (https://github.com/openclaw/openclaw/pull/232132) and the
# macOS File menu window commands (https://github.com/openclaw/openclaw/pull/237186).
_final: prev:
let
  version = "2026.12.25";
  src = prev.fetchFromGitHub {
    owner = "openclaw";
    repo = "openclaw";
    tag = "v${version}";
    hash = "sha256-UbVVZw++A9GqqINRAKo6NSw2v78rb9KB1iB9engLldg=";
  };
in
prev.lib.optionalAttrs (prev ? openclaw-gateway) {
  openclaw-gateway =
    let
      fsSafeDarwinArm64 = prev.fetchurl {
        url = "https://registry.npmjs.org/@openclaw/fs-safe-darwin-arm64/-/fs-safe-darwin-arm64-0.29.1.tgz";
        hash = "sha256-a02hbhhSsk6wVZsvAGLnpsrMEZR1xic+mwzJVubx0rQ=";
      };
      fsSafeDarwinX64 = prev.fetchurl {
        url = "https://registry.npmjs.org/@openclaw/fs-safe-darwin-x64/-/fs-safe-darwin-x64-0.29.1.tgz";
        hash = "sha256-0IZkJywlXtVxUL4ZxZmzXbtDgAZKXtHSby4gAJLg5nI=";
      };
      base = prev.openclaw-gateway.override {
        gatewaySrc = src;
        pnpmDepsHash = "sha256-IxHN5MUY1On7QfNoEBoHe424tLCuBcaO9zA7GJmA75s=";
      };
      # nix-openclaw's normalization omits lockfile.ctimeNs, making this FOD hash non-reproducible.
      pnpmDeps = base.pnpmDeps.overrideAttrs (old: {
        postInstall = (old.postInstall or "") + ''
          if [ -f "$out/pnpm-lockfile-verified.jsonl" ]; then
            jq -c 'del(.lockfile.ctimeNs)' "$out/pnpm-lockfile-verified.jsonl" | LC_ALL=C sort -u > "$out/pnpm-lockfile-verified.jsonl.tmp"
            mv "$out/pnpm-lockfile-verified.jsonl.tmp" "$out/pnpm-lockfile-verified.jsonl"
          fi
        '';
      });
    in
    base.overrideAttrs (old: {
      inherit version pnpmDeps;
      inherit src;
      patches = (old.patches or [ ]) ++ [
        ../../patches/openclaw/worked-fold.patch
        ../../patches/openclaw/macos-window-commands.patch
      ];
      env = (old.env or { }) // {
        PNPM_DEPS = pnpmDeps;
        # The Nix sandbox hides the process cgroup limit from OpenClaw's heap budget.
        OPENCLAW_NIX_TSDOWN_MAX_OLD_SPACE_MB = "4096";
      };
      # The worker-deploy bundle downloads these pinned Darwin addons at build time.
      postPatch =
        (old.postPatch or "")
        + "\n"
        + ''
          mkdir -p .artifacts/worker-native-assets
          cp ${fsSafeDarwinArm64} .artifacts/worker-native-assets/darwin-arm64-0.29.1-d61b47d6a50bc3a2a66618fc2482a7e99894c73257cdd7f61f99481c2ab3a2ce.tgz
          cp ${fsSafeDarwinX64} .artifacts/worker-native-assets/darwin-x64-0.29.1-7e0b993efa9d036de05315b72f75542494d004845bc6688e521a0d1719d61e60.tgz
        '';
      passthru = (old.passthru or { }) // {
        inherit pnpmDeps;
        autoUpdate = false;
        updateFilename = "overlays/openclaw/temporary.nix";
        updateUrl = "https://github.com/openclaw/openclaw";
        updateGithubReleases = true;
        updateRegex = "^v([0-9]+\\.[0-9]+\\.[0-9]+)$";
      };
    });
}
