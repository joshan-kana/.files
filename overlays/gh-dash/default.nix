_: {
  nixpkgs.overlays = [
    (final: prev: {
      gh-dash = prev.gh-dash.overrideAttrs (
        finalAttrs: old: {
          version = "4.28.1";
          src = final.fetchFromGitHub {
            owner = "dlvhdr";
            repo = "gh-dash";
            rev = "v${finalAttrs.version}";
            hash = "sha256-P+tC4jCFvzsCjfo9oVbQSzIbG4hj/PgrTpSB73Z3+/I=";
          };
          vendorHash = "sha256-KtX46koRoAJxhCRWO93BYW3CirpV4BJFATM03CAB83Y=";
          # The UI tests infer the repository name from the checkout directory.
          postUnpack = (old.postUnpack or "") + ''
            mv source gh-dash
            sourceRoot=gh-dash
          '';
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };

          patches = (old.patches or [ ]) ++ [
            ../../patches/gh-dash/projects-v2.patch
            ../../patches/gh-dash/issue-relationships.patch
          ];

          meta = old.meta // {
            description = "GitHub dashboard with native Projects and issue relationships";
          };
        }
      );
    })
  ];
}
