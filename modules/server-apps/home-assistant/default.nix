{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) server;
  inherit (server.storage) appData;
  configDir = "${appData.root}/home-assistant";
in
{
  services.home-assistant = {
    enable = true;
    package = pkgs.home-assistant;
    inherit configDir;
    config = null;

    # Built-in integrations needing additional Nix runtime support.
    extraComponents = [
      "analytics"
      "cast"
      "default_config"
      "dlna_dms"
      "esphome"
      "go2rtc"
      "google_translate"
      "homekit"
      "homekit_controller"
      "ipp"
      "matter"
      "met"
      "radio_browser"
      "rpi_power"
      "samsungtv"
      "thread"
      "upnp"
      "wled"
    ];

    # Requirements declared by the mutable HACS/custom components in configDir.
    extraPackages =
      ps:
      with ps;
      [
        aiogithubapi
        beautifulsoup4
        tuya-device-handlers
        tuya-device-sharing-sdk
      ]
      ++ [ pkgs.tinytuya ];
  };

  hardware.bluetooth.enable = true;

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [
    8123
    21064 # HomeKit main bridge
    21065 # HomeKit Bambu camera bridge
  ];

  services.restic.backups.apps.exclude = [
    "${configDir}/www/media/ha-bambulab"
  ];

  users.users.hass = lib.mkIf config.services.home-assistant.enable {
    extraGroups = [ appData.group.name ];
  };

  systemd = {
    tmpfiles.rules = [
      "d ${configDir} 0750 hass hass - -"
      "Z ${configDir} - hass hass - -"
      "A+ ${configDir} - - - - g:${appData.group.name}:rwX,d:g:${appData.group.name}:rwx"
    ];

    # Tuya Local is rewritten by marketplace updates, so patch the Breville fan
    # speed range and fan speed/power DPS ordering before Home Assistant loads them.
    services.home-assistant.preStart = ''
      file=${configDir}/custom_components/tuya_local/devices/breville_airdynamic3d_fan.yaml
      if [ -f "$file" ] && ! ${pkgs.gnused}/bin/sed -n \
        '/^[[:space:]]*-[[:space:]]*id:[[:space:]]*3[[:space:]]*$/,/^[[:space:]]*-[[:space:]]*id:/p' "$file" \
        | ${pkgs.gnugrep}/bin/grep -q '^[[:space:]]*max:[[:space:]]*3[[:space:]]*$'; then
        # sed -i calls fchown, which the service's system call filter blocks.
        tmp="$file.tmp"
        ${pkgs.gnused}/bin/sed -E \
          '/^[[:space:]]*-[[:space:]]*id:[[:space:]]*3[[:space:]]*$/,/^[[:space:]]*-[[:space:]]*id:/ s/^([[:space:]]*max:[[:space:]]*)[0-9]+/\13/' "$file" > "$tmp"
        ${pkgs.coreutils}/bin/mv "$tmp" "$file"
      fi

      file=${configDir}/custom_components/tuya_local/fan.py
      patch=${../../../patches/tuya-local/fan-speed-order.patch}
      if [ -f "$file" ] && ! ${pkgs.gnugrep}/bin/grep -q \
        'self._speed_dps.get_values_to_set(self._device, percentage, values_to_set)' "$file" \
        && ${pkgs.patch}/bin/patch --dry-run --forward --batch --silent "$file" < "$patch"; then
        ${pkgs.patch}/bin/patch --forward --batch --silent --no-backup-if-mismatch "$file" < "$patch"
      fi
    '';
  };

  virtualisation.vmVariant.my.scopes.serverApps.homeAssistant.enable = lib.mkForce false;
}
