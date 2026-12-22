_: {
  nixpkgs.overlays = [
    (_final: prev: {
      nix-update = prev.nix-update.overridePythonAttrs (
        finalAttrs: old: {
          version = "1.17.1";
          src = prev.fetchFromGitHub {
            owner = "Mic92";
            repo = "nix-update";
            tag = "v${finalAttrs.version}";
            hash = "sha256-jl+wgLr2KdxZ5bkRR41SfYQTHIqOd9AkihZpa+5FEbM=";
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
