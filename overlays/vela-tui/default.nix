{ inputs, ... }:
{
  home-manager.sharedModules = [ inputs.vela.homeManagerModules.default ];

  nixpkgs.overlays = [
    (final: _prev: {
      vela-tui = inputs.vela.packages.${final.stdenv.hostPlatform.system}.vela-tui;
    })
  ];
}
