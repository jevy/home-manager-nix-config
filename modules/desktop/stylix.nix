# Stylix theming (cross-platform)
{ inputs, ... }:
let
  stylixConfig =
    { lib, pkgs, ... }:
    {
      stylix = {
        enable = true;
        # The stylix input tracks master while nixpkgs/home-manager move on their
        # own schedule; the version-mismatch warning fires on every rebuild.
        enableReleaseChecks = false;
        # Defaults: wallpaper.strategy = "art-pinned" (desktop/wallpaper.nix)
        # overrides the image, and with themeFromArt the scheme too.
        image = lib.mkDefault (pkgs.callPackage ../../pkgs/lowpoly-wallpaper { });
        base16Scheme = lib.mkDefault "${pkgs.base16-schemes}/share/themes/gruvbox-material-dark-soft.yaml";
        opacity.popups = 0.9;

        fonts = {
          serif = {
            package = pkgs.dejavu_fonts;
            name = "DejaVu Serif";
          };
          sansSerif = {
            package = pkgs.dejavu_fonts;
            name = "DejaVu Sans";
          };
          monospace = {
            package = pkgs.nerd-fonts.meslo-lg;
            name = "MesloLGS Nerd Font Mono";
          };
          emoji = {
            package = pkgs.noto-fonts-color-emoji;
            name = "Noto Color Emoji";
          };
        };
      };
    };

  # Stylix still sets programs.rofi.font, renamed to settings.font in
  # home-manager. We don't use rofi. TODO: drop once stylix migrates.
  stylixHmConfig = {
    stylix.targets.rofi.enable = false;
    # Same as stylixConfig: the HM profile under NixOS does its own release check.
    stylix.enableReleaseChecks = false;
  };
in
{
  # NixOS stylix
  flake.modules.nixos.stylix =
    { pkgs, ... }:
    {
      imports = [
        inputs.stylix.nixosModules.stylix
        stylixConfig
      ];

      # Stylix's kmscon target sets services.kmscon.{extraConfig,fonts}, which
      # were removed in nixpkgs unstable. Keep it disabled. NixOS-only: the
      # home-manager stylix module has no kmscon target, so this can't live in
      # the shared stylixConfig.
      stylix.targets.kmscon.enable = false;

      # Stylix's regreet target sets programs.regreet.*, renamed in nixpkgs
      # unstable to services.displayManager.regreet — every rebuild prints an
      # obsolete-option trace. We use tuigreet (see desktop/hyprland.nix), not
      # regreet, so disable the target. TODO: drop once stylix migrates to the
      # new option path.
      stylix.targets.regreet.enable = false;

      # The NixOS gtksourceview target overlays the library itself, forcing
      # source rebuilds of virt-manager, xournalpp, papers and libspelling on
      # every nixpkgs bump (stylix#2318). The home-manager module still themes
      # gtksourceview at runtime via ~/.local/share, so nothing is lost.
      stylix.targets.gtksourceview.enable = false;

      home-manager.sharedModules = [ stylixHmConfig ];
    };

  # Home-manager stylix (for macOS standalone)
  flake.modules.homeManager.stylix =
    { pkgs, ... }:
    {
      imports = [
        inputs.stylix.homeModules.stylix
        stylixConfig
        stylixHmConfig
      ];
    };
}
