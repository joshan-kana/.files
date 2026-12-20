{
  config,
  lib,
  system,
  ...
}:

let
  inherit (config.my.users) primary;
  inherit (lib.systems.elaborate system) isDarwin isLinux;
  keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM01v4DRaKsAivpDi0NstPodbDNbnKzI22jzKIlp3X4X hermes@nixos-server"
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKO4DsSKm0m3OYaxKA6uL0lhx8qCQd3hEYKdnVknYiYz openclaw@nixos-server"
  ];
in
{
  config = lib.mkMerge [
    {
      users.users.${primary.name}.openssh.authorizedKeys.keys = keys;
      users.users.automation.openssh.authorizedKeys.keys = map (key: "restrict ${key}") keys;
    }
    (lib.optionalAttrs isLinux {
      users.users.automation = {
        isNormalUser = true;
        description = "Remote automation";
      };

      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "automation") {
            return polkit.Result.YES;
          }
        });
      '';
    })
    (lib.optionalAttrs isDarwin {
      users.knownUsers = [ "automation" ];
      users.users.automation = {
        uid = 503;
        description = "Remote automation";
        home = "/Users/automation";
        createHome = true;
        shell = "/bin/bash";
      };

      services.openssh.allowUsers = [
        primary.name
        "automation"
      ];
      security.sudo.extraConfig = "automation ALL=(root) NOPASSWD: ALL";
    })
  ];
}
