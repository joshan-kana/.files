_: {
  nixpkgs.overlays = [
    (_final: prev: {
      nix-update = prev.nix-update.overridePythonAttrs (
        finalAttrs: old: {
          version = "1.17.0";
          src = prev.fetchFromGitHub {
            owner = "Mic92";
            repo = "nix-update";
            tag = "v${finalAttrs.version}";
            hash = "sha256-TCOhUWb53V3nrJRD3JuADly1U9fNi0Z79QMcjhbefHg=";
          };
          patches = (old.patches or [ ]) ++ [ ../../patches/nix-update/portable-hash-prefetch.patch ];
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        }
      );
    })
  ];
}
