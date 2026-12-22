_: {
  nixpkgs.overlays = [
    (final: _prev: {
      monaspace-tuned = final.callPackage ./package.nix { };
    })
  ];
}
