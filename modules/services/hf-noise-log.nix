# HF noise logger: samples the noise floor once a minute with the RSPdx,
# riding along with the WSPR beacon, so we can trace the local noise source
# (when it switches on/off, which bands, what it looks like).
#
#   WSPR beacon ── hops the IC-7300: 80/40 at night, 40/20/10 by day
#   7300 band-pass filter ─▶ J1431 ─▶ PTRX-7300 ─▶ RSPdx ─▶ hf-noise-log
#
# The RSPdx only hears the band the 7300's filter passes (the PTRX-7300 taps
# after the filters), so the logger centres on the 7300's dial and looks at
# ±0.75 MHz around it. The 40m filter window also covers 41m and the top of
# 49m shortwave. It only READS the rig over wfview's :4532 (dial, PTT,
# S-meter), never tunes it, and skips minutes where WSPR is transmitting.
#
# Output: ~/noise/log/samples-YYYY-MM-DD.csv and cells-YYYY-MM-DD.csv (UTC days).
# Report: `hf-noise-report [YYYY-MM-DD]` (night starting that local date),
# also run by a timer at 10:15 → ~/noise/log/report-<date>.png/.txt
#
# The RSPdx is single-tuner. The logger opens it only for ~2 s a minute, but
# starting sdrpp-server or sdrangel-server stops it (Conflicts), and SparkSDR
# will fight it. Afterwards: `systemctl --user start hf-noise-log`.
#
#   journalctl --user -u hf-noise-log -f     # live: one line per minute
#
# Alerts: when 80/40m goes ≥3 dB above that dial's calm baseline AND spiky
# (>3.5) for 3 samples, it POSTs "HF noise ON" to Apprise (key home, tag ha →
# Home Assistant), and "OFF" after 10 calm samples. Replay logs through the
# detector without the radio:  python3 hf-noise-log.py --backtest --dir <log dir>
# (2026-12-19 backtest: one ON 21:51, OFF 23:29, no false alarms in ~920 samples.)
#
# Findings go in Obsidian (Second Brain): "Amateur Radio" → "2026-12-19 - HF
# Noise Floor Survey". Script: hf-noise-log.py / hf-noise-report.py (here).
{ ... }:
{
  flake.modules.nixos.hfNoiseLog =
    { pkgs, ... }:
    let
      py = pkgs.python3.withPackages (p: [ p.soapysdr p.numpy p.matplotlib ]);
      env = {
        SOAPY_SDR_PLUGIN_PATH = "${pkgs.soapysdrplay}/${pkgs.soapysdr.searchPath}";
        # Noise ON/OFF alerts (see Detector in hf-noise-log.py). Apprise config
        # key "home", tag "ha" = Home Assistant only (not its slack/email URLs).
        # Alerts OFF since 2026-12-23 (logging only, until the RT-950 Pro arrives).
        # To turn them back on, set:
        #   HF_NOISE_APPRISE = "https://apprise.jevy.org/notify/home";
        HF_NOISE_APPRISE = "";
        HF_NOISE_APPRISE_TAG = "ha";
      };
      report = pkgs.writeShellScriptBin "hf-noise-report" ''
        exec ${py}/bin/python3 ${./hf-noise-report.py} "$@"
      '';
    in
    {
      environment.systemPackages = [ report ];

      systemd.user.services.hf-noise-log = {
        description = "HF noise floor logger (RSPdx, follows the WSPR dial)";
        wantedBy = [ "default.target" ];
        conflicts = [ "sdrpp-server.service" "sdrangel-server.service" ];
        environment = env;
        serviceConfig = {
          ExecStart = "${py}/bin/python3 ${./hf-noise-log.py}";
          Restart = "always";
          RestartSec = 30;
        };
      };

      systemd.user.services.hf-noise-report = {
        description = "Overnight HF noise report";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${report}/bin/hf-noise-report";
        };
      };
      systemd.user.timers.hf-noise-report = {
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 10:15:00";
          Persistent = true;
        };
      };
    };
}
