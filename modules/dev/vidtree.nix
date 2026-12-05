# vidtree — top-down outliner for YouTube videos (PocketBase + React/Vite in
# ~/code/personal/vidtree, served on http://127.0.0.1:8090).
#
# Three things land here:
#   * two Claude skills, each symlinked straight to the repo's skills/ dir so
#     skill edits take effect immediately without a rebuild:
#       - ~/.claude/skills/vidtree: PocketBase API, data model, brainstorming;
#       - ~/.claude/skills/youtube-outline-editor: the editor pass (critique
#         against the channel MOC), which loads vidtree for the mechanics;
#   * a desktop entry "Video Outlines" opening http://127.0.0.1:8090;
#   * an optional user service running PocketBase on 127.0.0.1:8090 (off by
#     default; dev sessions normally use `devenv up` in the repo).
{ ... }:
{
  flake.modules.homeManager.vidtree =
    { pkgs, lib, config, ... }:
    let
      repo = "${config.home.homeDirectory}/code/personal/vidtree";
      cfg = config.services.vidtree;
    in
    {
      options.services.vidtree.enable = lib.mkEnableOption "vidtree PocketBase server as a user service";

      config = {
        # Live symlink to the repo so SKILL.md stays in sync with PocketBase hooks.
        home.file.".claude/skills/vidtree".source =
          config.lib.file.mkOutOfStoreSymlink "${repo}/skills/vidtree";
        home.file.".claude/skills/youtube-outline-editor".source =
          config.lib.file.mkOutOfStoreSymlink "${repo}/skills/youtube-outline-editor";

        xdg.desktopEntries.vidtree = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
          name = "Video Outlines";
          genericName = "Video outliner";
          comment = "Top-down outlines for YouTube videos";
          exec = "${pkgs.xdg-utils}/bin/xdg-open http://127.0.0.1:8090";
          icon = "accessories-text-editor";
          categories = [ "Office" ];
          terminal = false;
        };

        systemd.user.services.vidtree = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isLinux) {
          Unit.Description = "vidtree PocketBase server on 127.0.0.1:8090";
          Service = {
            ExecStart = lib.concatStringsSep " " [
              "${pkgs.pocketbase}/bin/pocketbase serve"
              "--http=127.0.0.1:8090"
              "--dir=${repo}/backend/pb_data"
              "--migrationsDir=${repo}/backend/pb_migrations"
              "--hooksDir=${repo}/backend/pb_hooks"
              "--publicDir=${repo}/web/dist"
            ];
            Restart = "on-failure";
          };
          Install.WantedBy = [ "default.target" ];
        };
      };
    };
}
