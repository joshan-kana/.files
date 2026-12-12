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
  source = "integrations/bitwarden/BitwardenView.qml";
  view = ./BitwardenView.qml;
  extraQml = [
    ./BitwardenDetails.qml
    ./BitwardenGenerator.qml
  ];
  keepAlive = true;
  backend = lib.getExe (import ./package.nix { inherit pkgs; });
}
