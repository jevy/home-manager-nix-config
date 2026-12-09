# Vicinae — open-source Raycast-style launcher on ⌘Space: apps, clipboard
# history, snippets with keyword expansion.
#
# Homebrew cask, not pkgs.vicinae, for the monitorcontrol.nix reason: the
# hotkey, paste and snippet expansion all need Accessibility, and nixpkgs'
# build is ad-hoc signed, so every rebuild of it would revoke the grant. The
# cask keeps the vendor signature. home-manager's programs.vicinae is
# Linux-only (it asserts the platform), so settings live in the app's GUI.
#
# Run by a LaunchAgent rather than its own login item, same as monitorcontrol,
# so a crash restarts it.
#
# AFTER THE FIRST REBUILD: grant Accessibility on first launch, then set
# Settings → Global shortcuts → Toggle to ⌘Space (the default is ⌥Space). The
# Spotlight unbind below may need a logout before ⌘Space is free.
{ ... }:
{
  flake.modules.darwin.vicinae =
    { config, ... }:
    {
      homebrew = {
        enable = true;
        onActivation.cleanup = "none";
        casks = [ "vicinae" ];
      };

      # Spotlight's ⌘Space is symbolic hotkey 64. -dict-add merges; never
      # write the whole dict (see yabai.nix). Restore via System Settings →
      # Keyboard → Keyboard Shortcuts → Spotlight.
      system.activationScripts.postActivation.text = ''
        sudo --user=${config.system.primaryUser} -- defaults write com.apple.symbolichotkeys \
          AppleSymbolicHotKeys -dict-add 64 \
          '{enabled = 0; value = {parameters = (32, 49, 1048576); type = standard;};}' \
          || true
        sudo --user=${config.system.primaryUser} -- /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
          >/dev/null 2>&1 || true
      '';
    };

  flake.modules.homeManager.vicinae = { ... }: {
    launchd.agents.vicinae = {
      enable = true;
      config = {
        ProgramArguments = [ "/Applications/Vicinae.app/Contents/MacOS/Vicinae" ];
        RunAtLoad = true;
        KeepAlive.SuccessfulExit = false;
        ProcessType = "Interactive";
      };
    };
  };
}
