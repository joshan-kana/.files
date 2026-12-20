{
  elevation ? false,
}:
{
  my.scopes = {
    networking.ssh.agentAccess.enable = true;
    system.privilegeWorker.enable = elevation;
  };
}
