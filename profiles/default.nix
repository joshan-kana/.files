{
  lib,
  moduleRegistry,
}:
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
    serverApps
    backups
    ;

  my.scopes = {
    networking.ssh.agentAccess.enable = lib.mkDefault false;
    system.privilegeWorker.enable = lib.mkDefault false;

    appimage.enable = lib.mkDefault false;
    audio.enable = lib.mkDefault false;
    desktop.enable = lib.mkDefault false;
    desktopApps.enable = lib.mkDefault false;
    serverApps.enable = lib.mkDefault false;
  };
}
