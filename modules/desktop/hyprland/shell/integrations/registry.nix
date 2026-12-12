{
  bitwarden = {
    scope = import ./bitwarden;
    palette = import ./bitwarden/palette.nix;
    keybindings = import ./bitwarden/keybindings.nix;
  };
}
