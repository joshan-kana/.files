{
  config,
  lib,
  system,
  ...
}:

let
  inherit (config.my.users) primary;
  inherit (lib.systems.elaborate system) isDarwin isLinux;
  workerUser = "automation";
  keys = import ../networking/agent-ssh-keys.nix;
in
{
  config = lib.mkMerge [
    {
      users.users.${workerUser} = {
        description = "Remote automation";
        openssh.authorizedKeys.keys = map (key: "restrict ${key}") keys;
      };
    }
    (lib.optionalAttrs isLinux {
      users.users.${workerUser}.isNormalUser = true;

      security.polkit.extraConfig = ''
        polkit.addRule(function(action, subject) {
          if (action.id == "org.freedesktop.systemd1.manage-units" && subject.user == "${workerUser}") {
            return polkit.Result.YES;
          }
        });
      '';
    })
    (lib.optionalAttrs isDarwin {
      users.knownUsers = [ workerUser ];
      users.users.${workerUser} = {
        home = "/Users/${workerUser}";
        createHome = true;
        shell = "/bin/bash";
      };

      services.openssh.allowUsers = [
        primary.name
        workerUser
      ];
      security.sudo.extraConfig = "${workerUser} ALL=(root) NOPASSWD: ALL";
    })
  ];
}
