{
  config,
  lib,
  ...
}:

{
  services.webhook = {
    ip = "127.0.0.1";
    port = 9001;
  };

  services.nginx = {
    enable = true;
    recommendedProxySettings = true;
    virtualHosts."webhook-ingress" = {
      listen = [
        {
          addr = "127.0.0.1";
          port = ingressPort;
        }
      ];
      extraConfig = "client_max_body_size 25m;";
      locations."/".proxyPass = "http://127.0.0.1:${toString config.services.webhook.port}";
    };
  };

  systemd.services.nginx.after = [ "webhook.service" ];

  systemd.services.tailscale-funnel-webhooks = {
    description = "Expose the webhook receiver through Tailscale Funnel";
    after = [
      "tailscaled-autoconnect.service"
      "webhook.service"
      "nginx.service"
    ];
    wants = [
      "webhook.service"
      "nginx.service"
    ];
    wantedBy = [ "tailscaled-autoconnect.service" ];
    script = ''
      ${config.services.tailscale.package}/bin/tailscale funnel \
        --bg \
        --yes \
        --https=443 \
        http://127.0.0.1:9000
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = false;
    };
  };

  virtualisation.vmVariant.dotfiles.scopes.serverApps.webhook.enable = lib.mkForce false;
}
