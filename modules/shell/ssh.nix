# SSH client configuration
{ ... }:
{
  flake.modules.homeManager.ssh = { config, ... }: {
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      includes = [ "config.local" ];
      settings."*" = {
        IdentityFile = "${config.sops.secrets.ssh_private_key.path}";
        AddKeysToAgent = "yes";
      };
      # In-cluster herdr session server (home-infrastructure-flux apps/devbox).
      # herdr.jevy.org is blocky customDNS -> 192.168.1.224 (MetalLB), so it
      # resolves on the home LAN and over the WireGuard tunnel, no Tailscale.
      # Used by `herdr --remote devbox` / `herdr machine add devbox`. Matches the
      # bare DNS name too, so `ssh herdr.jevy.org` (and the desktop app) get User dev.
      settings."devbox herdr.jevy.org" = {
        HostName = "herdr.jevy.org";
        User = "dev";
        ForwardAgent = "no";
      };
    };

    home.file.".ssh/id_ed25519.pub".text =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICLzgDQQ5nqhEmiNZwdU8+SXxbl0tC3LLNAa+kO4KKNw jevin@quickjack.ca\n";
  };
}
