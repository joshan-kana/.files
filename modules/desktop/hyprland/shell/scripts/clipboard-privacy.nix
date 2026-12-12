{ pkgs }:

pkgs.writeShellApplication {
  name = "desktop-shell-clipboard-private";
  runtimeInputs = with pkgs; [
    python3
    systemd
    wl-clipboard
  ];
  text = ''
    exec python3 ${./clipboard-privacy.py} "$@"
  '';
}
