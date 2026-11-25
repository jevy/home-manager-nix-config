# focuslog — local-only record of where attention goes on mac-work.
#
#   yabai signals ──────────────┐
#   herdr socket (focus events) ├─▶ ~/.local/share/focuslog/YYYY-MM-DD.jsonl ─▶ `focuslog report`
#   ioreg HIDIdleTime (afk) ────┘
#
# Needs no TCC grant of its own: window titles come from yabai, which already
# holds Accessibility. The log holds window titles (client and matter names),
# so it lives outside every repo with 0600 files — keep it that way.
#
# herdr focus is only meaningful while a terminal is the focused app; the
# report joins the two streams, the logger records them independently.
_:
let
  mkFocuslog =
    pkgs:
    pkgs.writers.writePython3Bin "focuslog" { doCheck = false; } (
      builtins.readFile ../../pkgs/focuslog.py
    );
in
{
  flake.modules.darwin.focuslog =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    let
      focuslog = mkFocuslog pkgs;
      yabai = config.services.yabai.package;
    in
    {
      services.yabai.extraConfig = lib.concatMapStrings (event: ''
        yabai -m signal --add label=focuslog_${event} event=${event} \
          action="PATH=${yabai}/bin:$PATH ${focuslog}/bin/focuslog yabai ${event}"
      '') [
        "window_focused"
        "application_front_switched"
        "window_title_changed"
        "space_changed"
      ];
    };

  flake.modules.homeManager.focuslog =
    { pkgs, lib, ... }:
    let
      focuslog = mkFocuslog pkgs;
    in
    {
      home.packages = [ focuslog ];

      launchd.agents.focuslog = {
        enable = true;
        config = {
          ProgramArguments = [
            (lib.getExe focuslog)
            "daemon"
          ];
          EnvironmentVariables.PATH = lib.makeBinPath [ pkgs.herdr ];
          RunAtLoad = true;
          KeepAlive = true;
          ProcessType = "Background";
        };
      };
    };
}
