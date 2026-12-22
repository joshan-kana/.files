_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        version = "4.5.2";
      in
      {
        nh = prev.nh.overrideAttrs (old: {
          inherit version;
          src = prev.fetchFromGitHub {
            owner = "nix-community";
            repo = "nh";
            tag = "v${version}";
            hash = "sha256-pcukQMZ+dkuwoH5hC7hcU6wPYeHFxd5tjyoZXUYR/WQ=";
          };
          cargoHash = "sha256-+DhqaVhtXY+/0jJdDUMkni/Wq9tAjQHVmnGf5NQWUTk=";
          # Exec the elevation program so it keeps the caller shell as its parent
          # and Polkit can reuse retained run0 authorization across invocations.
          patches = (old.patches or [ ]) ++ [ ../../patches/nh/exec-elevation.patch ];
          passthru = (old.passthru or { }) // {
            autoUpdate = false;
          };
        });
      }
    )
  ];
}
