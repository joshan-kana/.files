{ inputs, ... }: {
  nixpkgs.overlays = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isLinux (
        let
          # Isolate the deprecated libolm exception from the rest of the package set.
          upstream = import inputs.nixpkgs {
            inherit (prev.stdenv.hostPlatform) system;
            config.permittedInsecurePackages = [ "olm-3.2.16" ];
          };
        in
        {
          matrix-bridge-packages = {
            inherit (upstream)
              beeper-bridge-manager
              mautrix-whatsapp
              mautrix-signal
              mautrix-discord
              mautrix-meta
              ;
          };
        }
      )
    )
    (import ./temporary.nix)
  ];
}
