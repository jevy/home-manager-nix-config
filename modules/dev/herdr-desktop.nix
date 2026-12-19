# Herdr Desktop (`herdr-app`): the GUI window for herdr-core (`hc`), which
# runs the terminals and agents. NOT the same program as `herdr` (the terminal
# app in herdr.nix): separate backend, separate sessions, separate config
# (~/.config/herdr-app/). The window draws; the core keeps terminals alive when
# the window closes.
#
# Package only, for now. ~/.config/herdr-app/ (the Estro layout from
# munza/herdr-mods, its 8 mods, keys.json) was installed by hand on
# 2026-12-18 and is NOT managed here. Herdr writes into that folder itself
# (keys.json, mod.json settings via Better Config, state files), so bringing it
# under Nix needs writable copies, the same trap as herdr's config.toml.
#
# Both packages come from the `nixpkgs-herdr-desktop` pin (see flake.nix):
# the main `nixpkgs` lock has 0.1.15, too old for the Estro mods.
#
# HERDR_APP_NO_UPDATE=1 is upstream's switch for package managers: the in-app
# updater would otherwise try to replace a read-only store path.
{ inputs, ... }:
{
  flake.modules.homeManager.herdrDesktop =
    { pkgs, ... }:
    let
      pinned = inputs.nixpkgs-herdr-desktop.legacyPackages.${pkgs.stdenv.hostPlatform.system};
    in
    {
      home.packages = [
        pinned.herdr-desktop
        pinned.herdr-core
      ];

      home.sessionVariables.HERDR_APP_NO_UPDATE = "1";
    };
}
