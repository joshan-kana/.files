{ inputs, ... }:
{
  nixpkgs.overlays = [
    (final: _prev: {
      vela-tui = inputs.vela.packages.${final.stdenv.hostPlatform.system}.vela-tui;
    })
  ];
}
