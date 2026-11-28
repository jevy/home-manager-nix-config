# vidtree — top-down outliner for YouTube videos (markdown cards in
# ~/youtube/outlines, `vid` CLI, local corkboard UI). Built in
# ~/code/personal/vidtree; design doc under docs/superpowers/specs there.
#
# Replaced the manuskript spike (2026-11-28): Manuskript's binder/corkboard was
# the right shape but fiction-shaped, and its folder format renamed files on
# every reorder. vidtree keeps ids stable and keeps AI output in a drawer.
#
# Three things land here:
#   * the `vid` package from the repo's flake (pinned by inputs.vidtree);
#   * the Claude Code skill from the same pin, so the rules the skill teaches
#     (`--as claude`, drawer only) match the binary that enforces them;
#   * a desktop entry "Video Outlines" running `vid serve --open`, and an
#     optional user service for a server that is always up (off by default).
{ inputs, ... }:
{
  flake.modules.homeManager.vidtree =
    { pkgs, lib, config, ... }:
    let
      vidtree = inputs.vidtree.packages.${pkgs.stdenv.hostPlatform.system}.default;
      cfg = config.services.vidtree;
    in
    {
      options.services.vidtree.enable = lib.mkEnableOption "vidtree server as a user service";

      config = {
        home.packages = [ vidtree ];

        # Plain store symlink: Claude Code only reads skill directories.
        home.file.".claude/skills/vidtree".source = "${inputs.vidtree}/skills/vidtree";

        xdg.desktopEntries.vidtree = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          name = "Video Outlines";
          genericName = "Video outliner";
          comment = "Top-down outlines for YouTube videos";
          exec = "${vidtree}/bin/vid serve --open";
          icon = "accessories-text-editor";
          categories = [ "Office" ];
          terminal = false;
        };

        systemd.user.services.vidtree = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
          Unit.Description = "vidtree server on 127.0.0.1:7777";
          Service = {
            ExecStart = "${vidtree}/bin/vid serve";
            Restart = "on-failure";
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
