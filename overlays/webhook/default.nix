_: {
  nixpkgs.overlays = [
    (_final: prev: {
      webhook = prev.webhook.overrideAttrs (old: {
        version = "${old.version}-patched";
        __intentionallyOverridingVersion = true;

        patches = (old.patches or [ ]) ++ [
          ../../patches/webhook/max-body-size.patch
        ];
        passthru = (old.passthru or { }) // {
          autoUpdate = false;
          updateMode = "skip";
          updateSource = false;
          updateScript = null;
          updateFilename = "overlays/webhook/default.nix";
        };
      });
    })
  ];
}
