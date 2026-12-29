# Temporary: mautrix-discord 0.7.7 is rejected by Discord; 0.7.8 fixes it but is not in
# the locked nixos-unstable snapshot yet.
# Remove this overlay and its import once the locked nixpkgs includes 0.7.8.
_final: prev:
prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux {
  matrix-bridge-packages = prev.matrix-bridge-packages // {
    mautrix-discord = prev.matrix-bridge-packages.mautrix-discord.overrideAttrs (old: {
      version = "0.7.8";
      src = prev.fetchFromGitHub {
        owner = "mautrix";
        repo = "discord";
        rev = "v0.7.8";
        hash = "sha256-Lh0nqTLLidQanael88vyI7qUTSzkiYvBOgecl7dwuwY=";
      };
      vendorHash = "sha256-X8+1BEKwIKd24MFOlWSdh4ce6MF0CY1AA7LMkWdYzu0=";
      meta = (old.meta or { }) // {
        changelog = "https://github.com/mautrix/discord/blob/v0.7.8/CHANGELOG.md";
      };
      passthru = (old.passthru or { }) // {
        autoUpdate = false;
      };
    });
  };
}
