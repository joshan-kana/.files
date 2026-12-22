{
  lib,
  stdenvNoCC,
  monaspace,
  python3,
  texture ? "Neon",
  wght ? 400,
  wdth ? 100,
  slnt ? 0,
}:
let
  family = "Monaspace ${texture} Tuned";
  postscript = "Monaspace${texture}Tuned-Regular";
in
stdenvNoCC.mkDerivation {
  pname = "monaspace-tuned";
  inherit (monaspace) version;

  dontUnpack = true;
  nativeBuildInputs = [ (python3.withPackages (ps: [ ps.fonttools ])) ];

  buildPhase = ''
    runHook preBuild
    mkdir -p out
    python3 ${./make-instance.py} \
      "${monaspace.variable}/share/fonts/truetype/Monaspace ${texture} Var.ttf" \
      out \
      ${lib.escapeShellArg family} \
      ${lib.escapeShellArg postscript} \
      ${toString wght} ${toString wdth} ${toString slnt}
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -d "$out/share/fonts/truetype/monaspace-tuned"
    install -m644 out/*.ttf "$out/share/fonts/truetype/monaspace-tuned/"
    runHook postInstall
  '';

  passthru.familyName = family;

  meta = {
    description = "Static Monaspace ${texture} instance with coding ligatures baked in";
    homepage = "https://monaspace.githubnext.com/";
    license = lib.licenses.ofl;
    platforms = lib.platforms.all;
  };
}
