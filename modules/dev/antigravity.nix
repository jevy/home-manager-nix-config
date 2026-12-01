# Google Antigravity, from nixpkgs (all unfree; hosts already set allowUnfree).
#   antigravity-ide  VS Code fork with the agent built in   (bin: antigravity-ide)
#   antigravity-cli  terminal agent TUI                     (bin: agy)
#   antigravity-hub  desktop app managing many agents       (bin: antigravity)
# antigravity-acp (ACP server for Zed/nvim) deliberately left out.
# nixpkgs tracks the IDE within ~a day of upstream; hub and cli lag more.
# The community flake jacopone/antigravity-nix updates faster if that matters.
{
  flake.modules.homeManager.antigravity =
    { pkgs, ... }:
    {
      home.packages = [
        pkgs.antigravity-ide
        pkgs.antigravity-cli
        pkgs.antigravity-hub
      ];
    };
}
