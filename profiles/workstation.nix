{
  lib,
  moduleRegistry,
}:
lib.recursiveUpdate (import ./default.nix { inherit lib moduleRegistry; }) {
  my.scopes = {
    appimage.enable = true;
    audio.enable = true;
    desktop = {
      enable = true;
      gnome.enable = false;
      mediaSession.enable = false;
    };
    desktopApps = {
      enable = true;
      kdeConnect.enable = false;
      kodi.enable = false;
      librespot.enable = false;
    };
  };
}
