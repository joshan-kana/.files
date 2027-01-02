{
  nixpkgs.overlays = [
    (final: prev: {
      kitty = prev.kitty.overrideAttrs (
        finalAttrs: old: {
          version = "0.51.1";
          src = prev.fetchFromGitHub {
            owner = "kovidgoyal";
            repo = "kitty";
            tag = "v0.51.1";
            hash = "sha256-ioQlffhcAJUI78Y+wMfd5q9Uwn19ZeAq8V0qpzo4glA=";
          };
          inherit
            (
              (prev.buildGo126Module {
                pname = "kitty-go-modules";
                inherit (finalAttrs) src version;
                vendorHash = "sha256-fur8v4/MaorI7oPgzAUOD3TLIu2dNi3zZY60dL1gUoY=";
              })
            )
            goModules
            ;
          patches = (old.patches or [ ]) ++ [
            ../../patches/kitty/smooth-cursor.patch
            # Drop with the upstream pager cursor mode once kitty 1.0.0 is pinned.
            ../../patches/kitty/keyboard-selection.patch
          ];
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        }
      );
      kitty-virgl = final.kitty.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ../../patches/kitty/fix-virgl-srgb.patch ];
      });
    })
  ];
}
