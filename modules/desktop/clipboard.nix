# Clipboard management and rofi launcher
{ ... }:
{
  flake.modules.homeManager.clipboard =
    { config, lib, pkgs, ... }:
    {
      home.packages = [ pkgs.wl-clipboard ];

      programs.rofi = {
        enable = true;
        plugins = [
          pkgs.rofi-emoji
          pkgs.rofi-calc
          pkgs.rofi-power-menu
        ];
      };

      services.cliphist.enable = true;

      # `mod` is a Lua local defined in modules/desktop/hyprland.nix
      # (Ctrl+Alt+Super). home-manager renders every setting into the one
      # hyprland.lua, so it resolves here even though these binds are merged
      # in from another module.
      wayland.windowManager.hyprland.settings.bind =
        let
          noctalia = config.desktopShell == "noctalia";
          noctaliaBin = "${pkgs.noctalia}/bin/noctalia";
          lua = lib.generators.mkLuaInline;
          bind = key: cmd: {
            _args = [
              (lua ''mod .. " + ${key}"'')
              (lua "hl.dsp.exec_cmd(${lib.generators.toLua { } cmd})")
            ];
          };
        in
        [
          (bind "V" (if noctalia then "${pkgs.cliphist}/bin/cliphist list | ${noctaliaBin} dmenu | ${pkgs.cliphist}/bin/cliphist decode | ${pkgs.wl-clipboard}/bin/wl-copy" else "${pkgs.cliphist}/bin/cliphist list | rofi -dmenu -p clipboard | ${pkgs.cliphist}/bin/cliphist decode | ${pkgs.wl-clipboard}/bin/wl-copy"))
          (bind "period" (if noctalia then "${noctaliaBin} msg panel-toggle launcher '/emo '" else "rofi -modes emoji -show emoji"))
        ];
    };
}
