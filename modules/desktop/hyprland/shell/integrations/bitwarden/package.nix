{ pkgs }:

pkgs.writeShellApplication {
  name = "desktop-shell-bitwarden";
  runtimeInputs = with pkgs; [
    (import ../../scripts/clipboard-privacy.nix { inherit pkgs; })
    (python3.withPackages (python: [
      python.pexpect
      python.dbus-next
    ]))
    bitwarden-cli
    libsecret
    wl-clipboard
  ];
  text = ''
    exec python3 ${./bitwarden-adapter.py} "$@"
  '';
}
