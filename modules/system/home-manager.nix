{ config, ... }: {
  home-manager = {
    backupFileExtension = "before-nix";
    extraSpecialArgs.configurationName = config.my.profile.name;
    sharedModules = [ ../options ];
  };
}
