# nightlight: drive wlsunset (modules/desktop/apps.nix) from a key and a bar icon.
#
#   nightlight toggle   cycle auto -> day -> night -> auto ($mod+D -> n, or click the bar icon)
#   nightlight watch    print the mode as JSON lines for the Noctalia bar widget
#
# wlsunset has no way to ask it for its mode: SIGUSR1 just advances it
# (forced high temp, forced low temp, back to automatic; measured on 0.4.0).
# So `toggle` records the mode it moved to, stamped with wlsunset's PID. A
# restarted wlsunset comes back in auto with a new PID, and the stale record
# is then ignored instead of showing the wrong icon.
{ writeShellApplication, procps, inotify-tools, coreutils }:
writeShellApplication {
  name = "nightlight";
  runtimeInputs = [ procps inotify-tools coreutils ];
  text = ''
    DIR="''${XDG_RUNTIME_DIR:-/tmp}/nightlight"
    FILE="$DIR/mode"
    mkdir -p "$DIR"

    current() {
      local pid rec_pid rec_mode
      pid=$(pgrep -x wlsunset | head -1 || true)
      if [ -z "$pid" ]; then echo off; return; fi
      [ -f "$FILE" ] && read -r rec_pid rec_mode < "$FILE"
      if [ "''${rec_pid:-}" = "$pid" ]; then echo "$rec_mode"; else echo auto; fi
    }

    case "''${1:-}" in
      toggle)
        pid=$(pgrep -x wlsunset | head -1) || { echo "wlsunset not running" >&2; exit 1; }
        case $(current) in
          auto) next=day ;;
          day) next=night ;;
          *) next=auto ;;
        esac
        kill -USR1 "$pid"
        echo "$pid $next" > "$FILE.tmp"
        mv "$FILE.tmp" "$FILE"
        ;;
      watch)
        while true; do
          case $(current) in
            day) echo '{"text": "", "glyph": "sun", "alt": "day"}' ;;
            night) echo '{"text": "", "glyph": "moon", "alt": "night"}' ;;
            off) echo '{"text": "", "glyph": "sun-moon", "alt": "error"}' ;;
            *) echo '{"text": "", "glyph": "sun-moon", "alt": "auto"}' ;;
          esac
          # Wakes on a toggle; the timeout catches a wlsunset restart.
          inotifywait -qq -t 30 -e close_write,moved_to "$DIR" || true
        done
        ;;
      *) echo "usage: nightlight {toggle|watch}" >&2; exit 1 ;;
    esac
  '';
}
