# nightlight: switch wlsunset (modules/desktop/apps.nix) on or off from a key
# and a bar icon.
#
#   nightlight toggle   on (wlsunset follows the sun) <-> off ($mod+D -> n, or click the bar icon)
#   nightlight watch    print the state as JSON lines for the Noctalia bar widget
#
# Two states only, on purpose: wlsunset's own SIGUSR1 modes force day or
# night and then ignore sunrise/sunset until signalled again, which left the
# screen orange all day once. "Off" stops the user service instead; the
# compositor drops the gamma ramp when wlsunset exits, so colours go back to
# normal. A home-manager switch that changes the wlsunset unit, or a new
# login, starts it again.
{ writeShellApplication, systemd, inotify-tools, coreutils }:
writeShellApplication {
  name = "nightlight";
  runtimeInputs = [ systemd inotify-tools coreutils ];
  text = ''
    DIR="''${XDG_RUNTIME_DIR:-/tmp}/nightlight"
    mkdir -p "$DIR"

    current() {
      if systemctl --user is-active --quiet wlsunset.service; then echo on; else echo off; fi
    }

    case "''${1:-}" in
      toggle)
        if [ "$(current)" = on ]; then
          systemctl --user stop wlsunset.service
        else
          systemctl --user start wlsunset.service
        fi
        # Wakes `watch` so the bar icon updates at once.
        touch "$DIR/changed"
        ;;
      watch)
        while true; do
          case $(current) in
            on) echo '{"text": "", "glyph": "moon", "alt": "on"}' ;;
            *) echo '{"text": "", "glyph": "moon-off", "alt": "off"}' ;;
          esac
          # Wakes on a toggle; the timeout catches the service changing some
          # other way (login, home-manager switch, systemctl by hand).
          inotifywait -qq -t 30 -e close_write,attrib,create "$DIR" || true
        done
        ;;
      *) echo "usage: nightlight {toggle|watch}" >&2; exit 1 ;;
    esac
  '';
}
