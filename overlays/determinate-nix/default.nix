{ inputs, ... }: {
  nixpkgs.overlays = [
    (
      final: _prev:
      let
        inherit (inputs) determinate-nix;
        inherit (final.stdenv.hostPlatform) system;
        components =
          (import determinate-nix.inputs.nixpkgs {
            inherit system;
            overlays = [ determinate-nix.overlays.internal ];
          }).nixComponents2.overrideScope
            (
              _final: prev: {
                nix-store = prev.nix-store.overrideAttrs (old: {
                  patches = (old.patches or [ ]) ++ [
                    ../../patches/determinate-nix/release-remote-output-locks.patch
                  ];
                });
                nix-cli = prev.nix-cli.overrideAttrs (old: {
                  patches = (old.patches or [ ]) ++ [
                    ../../patches/determinate-nix/lock-remote-output-imports.patch
                  ];
                  passthru = (old.passthru or { }) // {
                    autoUpdate = false;
                  };
                });
              }
            );
      in
      {
        determinate-nix-cli = components.nix-cli;
        determinate-nix-manpages = determinate-nix.packages.${system}.nix-manual-manpages-only;
      }
    )
  ];
}
