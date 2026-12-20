{ lib, moduleRegistry }:
{
  inherit (moduleRegistry)
    system
    nix
    theme
    cli
    networking
    appimage
    audio
    virtualisation
    desktop
    desktopApps
    backups
    ;
  my.scopes = {
    networking.ssh.agentAccess.enable = lib.mkDefault false;
    desktop.gnome.enable = false;
    system.privilegeWorker.enable = lib.mkDefault false;
  };
}
