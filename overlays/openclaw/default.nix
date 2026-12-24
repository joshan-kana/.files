{
  inputs,
  lib,
  system,
  ...
}:
{
  imports = lib.optionals (lib.systems.elaborate system).isLinux [
    inputs.nix-openclaw.nixosModules.openclaw-gateway
  ];

  nixpkgs.overlays = [
    (
      final: prev:
      prev.lib.optionalAttrs
        (builtins.hasAttr prev.stdenv.hostPlatform.system inputs.nix-openclaw.packages)
        {
          openclaw-gateway =
            let
              patchedSrc = prev.applyPatches {
                name = "openclaw-source-2026.12.19-worked-fold";
                src = prev.fetchFromGitHub {
                  owner = "openclaw";
                  repo = "openclaw";
                  rev = "52db31dfe20cd9f0021df2f2d87cd6956f94a407";
                  hash = "sha256-mMtyz6RrriUzusmwN1huhPwe6gPhBau+zipGnHSzBFg=";
                };
                patches = [ ../../patches/openclaw/worked-fold.patch ];
              };
              fsSafeDarwinArm64 = prev.fetchurl {
                url = "https://registry.npmjs.org/@openclaw/fs-safe-darwin-arm64/-/fs-safe-darwin-arm64-0.29.1.tgz";
                hash = "sha256-a02hbhhSsk6wVZsvAGLnpsrMEZR1xic+mwzJVubx0rQ=";
              };
              fsSafeDarwinX64 = prev.fetchurl {
                url = "https://registry.npmjs.org/@openclaw/fs-safe-darwin-x64/-/fs-safe-darwin-x64-0.29.1.tgz";
                hash = "sha256-0IZkJywlXtVxUL4ZxZmzXbtDgAZKXtHSby4gAJLg5nI=";
              };
              base = inputs.nix-openclaw.packages.${final.stdenv.hostPlatform.system}.openclaw-gateway.override {
                gatewaySrc = patchedSrc;
                pnpmDepsHash = "sha256-VA1/WosW2t/pFKeReXazpKFSqk3n9VYWLWB+aAc+lJ8=";
              };
            in
            base.overrideAttrs (old: {
              # The worker-deploy bundle downloads these pinned Darwin addons at build time.
              postPatch =
                (old.postPatch or "")
                + "\n"
                + ''
                  mkdir -p .artifacts/worker-native-assets
                  cp ${fsSafeDarwinArm64} .artifacts/worker-native-assets/darwin-arm64-0.29.1-d61b47d6a50bc3a2a66618fc2482a7e99894c73257cdd7f61f99481c2ab3a2ce.tgz
                  cp ${fsSafeDarwinX64} .artifacts/worker-native-assets/darwin-x64-0.29.1-7e0b993efa9d036de05315b72f75542494d004845bc6688e521a0d1719d61e60.tgz
                '';
              # The Nix sandbox hides the process cgroup limit from OpenClaw's heap budget.
              env = (old.env or { }) // {
                OPENCLAW_NIX_TSDOWN_MAX_OLD_SPACE_MB = "4096";
              };
              passthru = (old.passthru or { }) // {
                autoUpdate = false;
              };
            });
        }
    )
  ];
}
