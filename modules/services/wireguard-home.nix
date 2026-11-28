# WireGuard split tunnel to the homelab (server: apps/wireguard in the
# home-infrastructure-flux cluster repo, home.jevy.org:51820/udp).
#
# Manual on/off, never autostarted: on home wifi the tunnel is pointless.
#   wg-up      # sudo systemctl start wg-quick-wg-home, then shows the handshake
#   wg-down    # sudo systemctl stop  wg-quick-wg-home
#   wg-status  # sudo wg show wg-home (handshake / transfer counters)
# (aliases from homeManager.wireguardHome below)
#
# Why wg-quick and not a NetworkManager profile: nothing here manages NM
# profiles declaratively (no ensureProfiles), and wg-quick takes the keys from
# root-only files at runtime via privateKeyFile/presharedKeyFile.
#
# KEYS ARE NOT IN THIS REPO OR THE STORE. They live in root-owned 0600 files
# under /etc/wireguard, pulled once from 1Password (Private vault, item
# "Q4bex7soe6nsbtia5n6fxcts74", attachment lenovo-p14s.conf). sops-nix here is
# home-manager-only (user-owned secrets), so it doesn't fit a root service.
#
# DNS: this machine uses openresolv (no systemd-resolved), which has no
# per-domain routing. wg-quick registers the DNS below with `resolvconf -x`
# (exclusive), so ALL DNS goes to 192.168.1.218 while the tunnel is up and
# reverts when it goes down.
#
# Tailscale conflict: accept-routes is on (RouteAll) and Dream-Machine-Pro
# advertises 192.168.1.0/24, so tailscale's table 52 (ip rule 5270) wins over
# the main-table route wg-quick adds and LAN traffic goes via Tailscale even
# with this tunnel up. Both are meant to stay usable (Tailscale is the always-on
# path, this is the manual alternative when Tailscale performs badly), so
# postUp adds `ip rule to 192.168.1.0/24 lookup main` at priority 5000, above
# Tailscale's rules, and preDown removes it. While wg-home is up, LAN traffic
# uses it; when it is down, Tailscale takes over again untouched.
# Also, a foreign network that is itself 192.168.1.0/24 will shadow the tunnel.
#
# Endpoint resolution (measured 2026-11-23, library wifi): Tailscale split DNS
# sends jevy.org to the home resolver 192.168.1.218, which answers
# home.jevy.org with the LAN ingress 192.168.1.205. wg-quick resolves Endpoint
# through the system resolver, so with Tailscale up the peer endpoint became
# 192.168.1.205:51820 and never handshook (0 B received). The postUp below
# re-resolves the name via public resolvers and overrides the endpoint only
# when the answer is a public address. Public resolvers are filtered
# inconsistently on guest networks (1.1.1.1 and 8.8.4.4 timed out while
# 8.8.8.8, 9.9.9.9 and 1.0.0.1 answered), hence the list.
{ ... }:
{
  flake.modules.nixos.wireguardHome =
    { pkgs, ... }:
    let
      peerKey = "97R2xMZQaWArH1rap3JupmSRSy6zHqv8mQnzAcYLEC0=";
      endpointHost = "home.jevy.org";
      endpointPort = "51820";
      fixEndpoint = pkgs.writeShellScript "wg-home-fix-endpoint" ''
        set -u
        PATH=${pkgs.lib.makeBinPath [ pkgs.dnsutils pkgs.wireguard-tools pkgs.coreutils pkgs.gnugrep ]}
        for r in 9.9.9.9 8.8.8.8 1.1.1.1 1.0.0.1 8.8.4.4; do
          ip=$(dig +short +time=2 +tries=1 A ${endpointHost} @"$r" 2>/dev/null | grep -m1 -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$') || true
          [ -n "$ip" ] || continue
          case "$ip" in
            10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|100.6[4-9].*|100.[7-9][0-9].*|100.1[01][0-9].*|100.12[0-7].*)
              echo "wg-home: $r returned private $ip for ${endpointHost}, skipping" ;;
            *)
              echo "wg-home: endpoint ${endpointHost} -> $ip:${endpointPort} (via $r)"
              wg set wg-home peer ${peerKey} endpoint "$ip:${endpointPort}"
              exit 0 ;;
          esac
        done
        echo "wg-home: no public resolver answered; keeping wg-quick's endpoint" >&2
        exit 0
      '';
    in
    {
      networking.wg-quick.interfaces.wg-home = {
        autostart = false;
        address = [ "10.200.0.3/32" ];
        dns = [ "192.168.1.218" ];
        mtu = 1280;
        privateKeyFile = "/etc/wireguard/wg-home.key";
        # Runs after wg-quick's own key-loading postUp (NixOS appends ours).
        postUp = [
          "${fixEndpoint}"
          "ip rule add to 192.168.1.0/24 lookup main priority 5000"
        ];
        preDown = [ "ip rule del to 192.168.1.0/24 lookup main priority 5000 || true" ];

        peers = [
          {
            publicKey = peerKey;
            presharedKeyFile = "/etc/wireguard/wg-home.psk";
            endpoint = "${endpointHost}:${endpointPort}";
            allowedIPs = [
              "192.168.1.0/24"
              "10.200.0.0/24"
            ];
            persistentKeepalive = 25;
          }
        ];
      };
    };

  # Shell aliases for the tunnel above. Linux-only: the Mac has no wg-home.
  flake.modules.homeManager.wireguardHome =
    { ... }:
    {
      home.shellAliases = {
        wg-up = "sudo systemctl start wg-quick-wg-home && sleep 3 && sudo wg show wg-home";
        wg-down = "sudo systemctl stop wg-quick-wg-home";
        wg-status = "sudo wg show wg-home";
      };
    };
}
