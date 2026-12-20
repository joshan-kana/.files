{
  config,
  lib,
  pkgs,
}:

toString (
  pkgs.writeText "agent-gitconfig" (
    lib.generators.toGitINI {
      include.path = "/etc/gitconfig";
      user = {
        name = config.my.users.primary.fullName;
        inherit (config.my.users.primary) email;
      };
    }
  )
)
