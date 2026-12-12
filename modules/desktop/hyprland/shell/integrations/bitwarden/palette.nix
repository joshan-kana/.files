{ lib, pkgs }:

{
  id = "bitwarden";
  commandId = "bitwarden.search";
  title = "Search Bitwarden Vault";
  icon = "dialog-password";
  keywords = [
    "vault"
    "password"
    "credential"
  ];
  commands = [
    {
      id = "bitwarden.generate";
      title = "Generate Bitwarden Password";
      description = "Generate a password or passphrase";
      icon = "dialog-password";
      keywords = [
        "password"
        "passphrase"
        "generator"
        "bitwarden"
      ];
      viewAction = "generator";
    }
  ];
  source = "integrations/bitwarden/BitwardenView.qml";
  view = ./BitwardenView.qml;
  extraQml = [
    ./BitwardenDetails.qml
    ./BitwardenGenerator.qml
  ];
  keepAlive = true;
  backend = lib.getExe (import ./package.nix { inherit pkgs; });
}
