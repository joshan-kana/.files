{
  # Keep the always-on server independent of workstation builders.
  rank = 0;
  machine = {
    hostName = "nixos-server.home";
    publicHostKey = "c3NoLWVkMjU1MTkgQUFBQUMzTnphQzFsWkRJMU5URTVBQUFBSURZUjZOYjNuRDdqcFN0QlJEb1h2MFpEaUFwR1RxK1VUb3oxYTc4QVFMVFA=";
    systems = [
      "x86_64-linux"
      "aarch64-linux"
    ];
  };
}
