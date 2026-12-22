_: {
  nixpkgs.overlays = [
    (
      _final: prev:
      let
        mkTunedMono =
          {
            texture,
            wght,
            wdth,
            slnt,
          }:
          let
            family = "${texture} Tuned";
            postscript = "${texture}Tuned-Regular";
          in
          prev.stdenvNoCC.mkDerivation {
            pname = "tuned-mono";
            inherit (prev.monaspace) version;

            dontUnpack = true;
            nativeBuildInputs = [ (prev.python3.withPackages (ps: [ ps.fonttools ])) ];

            buildPhase = ''
              runHook preBuild
              mkdir -p out
              python3 ${./make-instance.py} \
                "${prev.monaspace.variable}/share/fonts/truetype/Monaspace ${texture} Var.ttf" \
                out \
                ${prev.lib.escapeShellArg family} \
                ${prev.lib.escapeShellArg postscript} \
                ${prev.lib.escapeShellArg prev.monaspace.version} \
                ${toString wght} ${toString wdth} ${toString slnt}
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall
              install -d "$out/share/fonts/truetype/tuned-mono"
              install -m644 out/*.ttf "$out/share/fonts/truetype/tuned-mono/"
              runHook postInstall
            '';

            passthru.familyName = family;

            meta = {
              description = "Static tuned monospace instance with coding ligatures baked in";
              homepage = "https://monaspace.githubnext.com/";
              license = prev.lib.licenses.ofl;
              platforms = prev.lib.platforms.all;
            };
          };
      in
      {
        tuned-mono = mkTunedMono;
      }
    )
  ];
}
