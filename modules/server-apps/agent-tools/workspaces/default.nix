{ pkgs, ... }:

{
  environment.systemPackages = [ pkgs.herdr-core ];
}
