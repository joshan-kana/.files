{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (config.my) networking server;

  inherit (networking) serverHost cachePort cacheUrl;
  inherit (server.niks3) r2AccountId r2Bucket;
  inherit (config.services) niks3;

  httpAddr = "127.0.0.1:5751";
  upstreamCacheKeyNames = lib.unique (
    builtins.map (key: builtins.head (lib.splitString ":" key)) (
      builtins.filter (key: key != networking.cachePublicKey) config.nix.settings.trusted-public-keys
    )
  );

  secretsRoot = "${server.secretsDir}/niks3";
  apiTokenSecret = "${secretsRoot}/api-token";
  r2AccessKeySecret = "${secretsRoot}/r2-access-key";
  r2SecretKeySecret = "${secretsRoot}/r2-secret-key";
  signingKeySecret = "${secretsRoot}/signing-key";
  readHtpasswdSecret = "${secretsRoot}/read.htpasswd";

  serverCredential = name: "/run/credentials/niks3.service/${name}";
  gcCredential = name: "/run/credentials/niks3-gc.service/${name}";
  nginxCredential = name: "/run/credentials/nginx.service/${name}";
in
{
  services.niks3 = {
    enable = true;
    inherit httpAddr;
    package = pkgs.niks3;
    serverPackage = pkgs.niks3-server;
    extraArgs = lib.concatMapStringsSep " " (
      key: "--upstream-cache-key-name ${key}"
    ) upstreamCacheKeyNames;

    apiTokenFile = serverCredential "api-token";
    signKeyFiles = [ (serverCredential "signing-key") ];

    s3 = {
      endpoint = "${r2AccountId}.r2.cloudflarestorage.com";
      bucket = r2Bucket;
      region = "auto";
      useSSL = true;
      accessKeyFile = serverCredential "r2-access-key";
      secretKeyFile = serverCredential "r2-secret-key";
    };

    inherit cacheUrl;

    readProxy = {
      enable = true;
      redirectTTL = "15m";
    };

    oidc.providers.github = {
      issuer = "https://token.actions.githubusercontent.com";
      audience = cacheUrl;
      boundClaims = {
        repository = [ "joshan-kana/.files" ];
        repository_owner = [ "joshan-kana" ];
      };
      scopes = [ "write" ];
    };
  };

  systemd.services.niks3 = {
    unitConfig.AssertPathExists = [
      apiTokenSecret
      r2AccessKeySecret
      r2SecretKeySecret
      signingKeySecret
    ];

    serviceConfig.LoadCredential = [
      "api-token:${apiTokenSecret}"
      "r2-access-key:${r2AccessKeySecret}"
      "r2-secret-key:${r2SecretKeySecret}"
      "signing-key:${signingKeySecret}"
    ];
  };

  systemd.services.niks3-gc = lib.mkIf niks3.gc.enable {
    unitConfig.AssertPathExists = [ apiTokenSecret ];

    serviceConfig = {
      LoadCredential = [ "api-token:${apiTokenSecret}" ];
      # GC runs in its own unit, so its credential path differs from niks3.service.
      ExecStart = lib.mkForce ''
        ${lib.getExe' niks3.package "niks3"} gc \
          --server-url "http://${httpAddr}" \
          --auth-token-path "${gcCredential "api-token"}" \
          --older-than "${niks3.gc.olderThan}" \
          --failed-uploads-older-than "${niks3.gc.failedUploadsOlderThan}"
      '';
    };
  };

  services.nginx.virtualHosts."niks3-cache-read" = {
    serverName = serverHost;
    listen = [
      {
        addr = "0.0.0.0";
        port = cachePort;
      }
    ];

    extraConfig = "client_max_body_size 128m;";

    locations."/" = {
      proxyPass = "http://${httpAddr}";
      extraConfig = ''
        auth_basic "Nix binary cache";
        auth_basic_user_file ${nginxCredential "niks3-read-htpasswd"};
        proxy_read_timeout 300s;
        proxy_send_timeout 300s;
      '';
    };

    locations."/api/" = {
      proxyPass = "http://${httpAddr}";
      extraConfig = ''
        auth_basic off;
      '';
    };

    locations."= /health" = {
      return = "404";
    };

    locations."= /healthz" = {
      return = "404";
    };

    locations."= /readyz" = {
      return = "404";
    };

    locations."= /metrics" = {
      return = "404";
    };
  };

  systemd.services.nginx = {
    unitConfig.AssertPathExists = [ readHtpasswdSecret ];

    serviceConfig.LoadCredential = [
      "niks3-read-htpasswd:${readHtpasswdSecret}"
    ];
  };

  networking.firewall.interfaces.${server.lan.interface}.allowedTCPPorts = [ cachePort ];

  virtualisation.vmVariant.my.scopes.serverApps.niks3.enable = lib.mkForce false;
}
