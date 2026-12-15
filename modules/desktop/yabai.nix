# yabai + skhd — the tiling alternative to modules/desktop/aerospace.nix.
#
# ============================================================================
# THIS RUNS A FORKED yabai. The centred-master layout is NATIVE now.
# ============================================================================
#
# The plan block that used to live here (Steps 0..2: manual snap, signal-driven
# auto-snap, idempotence gate) ended at its own decision gate: Step 2, the
# fork, was executed on 2026-08-19 and the entire shell harness — centerMaster
# (~500 lines of tree surgery), centerMasterAuto (flock + bsp guard), eight
# yabai signals, and the warp-appended re-snap — was deleted with it. The full
# account of that era, including the seven measured bugs and the rejected
# experiments, is in this file's history at nix-config commit 37f559c. Read it
# before reinventing any of it; the bsp behavioural facts recorded there
# (split-from-aspect-ratio, warp side chosen by travel direction, promotion
# discarding orientation, async frames) are still true of bsp — they just no
# longer have anything to break here, because no script drives bsp any more.
#
# THE FORK adds a fourth layout, `master_center`, beside bsp|stack|float:
#
#   * quarter | centred master | quarter. One window: the centred master with
#     BOTH side columns empty. Two: left column + master, right column EMPTY.
#     Three or more: side columns subdivide vertically, first COUNT/2 slots
#     west, then the master, the rest east — the same 1|1|1 .. 4|1|3 series
#     the shell snap produced.
#   * `yabai -m config center_ratio 0.5` sets the master's fraction of the
#     available width (0.1..0.9, live-applies to master_center spaces).
#     hyprland.nix runs mfact = 0.45; set that here if the machines should
#     match exactly. The side columns split the remainder equally.
#   * SELF-MAINTAINING BY CONSTRUCTION: frames are computed in ONE pass inside
#     view_update, so every open/close/warp/space-switch lands the final
#     geometry with no intermediate states — the flashing that motivated the
#     fork cannot occur, and there is no event glue to wedge.
#   * A slot holds a window STACK, not just a window: `window --insert stack`
#     on a slot makes the next window join it, and the slot count (not the
#     window count) drives the column layout. Richer than the shell snap,
#     which counted windows.
#
# HOW IT IS BUILT: nixpkgs' stock yabai derivation (which compiles v7.1.25
# from source, aarch64 included) plus pkgs/yabai-master-center.patch. The
# patch is one commit, kept as a branch for rebasing:
#
#     ~/code/yabai                 clone of github.com/asmvik/yabai
#       branch master-center      = v7.1.25 + the layout commit
#
#   To update on a new upstream release: rebase master-center onto the new
#   tag, `make` to check it compiles, then
#     git format-patch -1 --stdout master-center > pkgs/yabai-master-center.patch
#   and bump/rebuild. If nixpkgs lags the release, the overlay arithmetic
#   still holds — the patch targets whatever src the derivation fetches, and
#   `git apply --check` against that tag is the pre-flight test.
#
# WHAT THE FORK TOUCHES (all in the one commit, ~230 lines):
#   * view.h/view.c — VIEW_MASTER_CENTER enum + view_master_center_update(),
#     which walks the leaves of the (otherwise untouched) bsp tree in order
#     and assigns each occupied leaf its frame directly. The tree is ONLY an
#     ordered container under this layout; splits and ratios are ignored.
#     view_add/remove_window_node re-run view_update themselves, mirroring
#     upstream's auto_balance pattern, so the batched (:AXBatching) flush
#     paths see final frames.
#   * message.c — parses `master_center` in `space --layout`, `config layout`
#     (global and --space), and adds `config center_ratio`.
#   * space_manager.{c,h} — center_ratio storage + live-refresh setter.
#   * window_manager.c — guard changes: warp/swap/insert/zoom-fullscreen now
#     ALLOWED on master_center; `--ratio` and zoom-parent REJECTED (they
#     consume internal-node areas, which this layout does not maintain).
#     `--resize` is accepted but a visual NO-OP on master_center spaces: it
#     ends in view_update, which reasserts canonical frames. Column sizes are
#     center_ratio's job, deliberately — fixed geometry is the point.
#
# STATUS: VERIFIED LIVE on 2026-08-19, macOS 26.6 arm64, SIP ENABLED, on the
# 5120x1440 ultrawide, driven by real window churn (spawned/killed Ghostty
# instances) rather than key presses. Measured, not inferred:
#
#   * THREE WINDOWS: 1274 | 2548 | 1274 at x=8/1286/3838, nothing floating —
#     PIXEL-EXACT quarters and half, better than the shell snap's 1275|2547|
#     1273, because frames are computed directly instead of through bsp
#     ratio rounding.
#   * SIX WINDOWS: slots 3|1|2, columns unchanged, left stack 3x462px and
#     right stack 2x695px with exact 4px gaps.
#   * SELF-MAINTAINING: every transition above happened on window create/
#     destroy alone — no keypress, no signals, no script.
#   * TEARDOWN HEALS: killing the three test windows returned the survivors
#     to exactly 1274 | 2548 | 1274.
#   * ONE WINDOW: centred 2548 at x=1286, BOTH quarters empty — the case
#     AeroSpace cannot express at all.
#   * TWO WINDOWS: 1274 @ x=8 + 2548 @ x=1286, right quarter EMPTY — the
#     layout this module exists for.
#   * center_ratio LIVE: 0.45 gave 1401 | 2293 | 1401 (2293 = 0.45 * 5096
#     exactly) in one reflow; 0.5 restored the original geometry.
#
# ALSO VERIFIED LIVE, same day, second session (all driven via the exact
# commands the keys run, plus real window churn):
#
#   * LAYOUT KEYS: stack (full-width 5104 at one origin, stack-index walks
#     with wrap 2->3->1), bsp (plain aspect-driven tiling, no reserved
#     quarter — correct), master_center restore, and the $mod+Y toggle in
#     both directions. The toggle's bsp case was THE ONE BUG this driving
#     session found — see the comment in layoutToggle.
#   * WARP BETWEEN SLOTS: columns hold canonical widths through every warp.
#     WHICH slot a warp lands in follows upstream's NaturalWarp distance
#     heuristic (message at window_manager.c :NaturalWarp), so a first
#     press can move within a column and a repeat press crosses into the
#     centre. Inherited bsp behaviour, not a layout bug; a deterministic
#     slot-swap warp would be a fork refinement if it grates.
#   * $modShift+Return: the next window JOINED the focused slot as a stack
#     (two windows sharing the centre at 2548px), and the columns counted
#     SLOTS, not windows — 5 windows, 4 slots, 2|1(x2)|1.
#   * MINIMISE: re-slotted to 2|1|1 while minimised; focusing the minimised
#     window restored and re-tiled it. Stack membership does NOT survive
#     minimise (yabai untiles on minimise — upstream behaviour).
#   * MONITORS, on the real two-display setup (ultrawide display 1 above,
#     built-in display 2 below): $modShift+U moved the window AND followed
#     focus; space 11 was already master_center and the lone window got the
#     exact centred half (w=744 on 1512px — the arithmetic holds on the
#     second geometry). $mod+U toggles both ways via the ||-fallback; the
#     arrows move south/north and correctly do nothing west/east; north
#     correctly fails at the top edge. ONE TRAP: `display --focus` onto an
#     EMPTY display does not stick — macOS keyboard focus snaps back to the
#     last focused window, so the query still reports the old display. With
#     any window present it works every time. Throw a window ($modShift+U)
#     rather than focusing an empty display.
#   * STALE QUERY ENTRIES STILL EXIST (lowercase app name, empty title,
#     has-ax-reference false) and do not inflate the slot count: an untiled
#     window is not a leaf — the fork structurally retired the COUNT-inflation
#     bug the shell snap had to filter around. They are only harmless when an
#     AX-backed sibling from the same pid exists; when it does not, yabai has
#     MISSED a real window (see missed_apps in the dock/undock resync).
#
# Firefox's 500px floor is unchanged app behaviour and was not re-measured.
#
# ============================================================================
# WHY THIS EXISTS (unchanged). AeroSpace cannot express an empty slot: two
# tiled columns always divide their whole container, so "quarter | centred
# half | empty quarter" is unreachable without floating windows through the
# Accessibility API, which put the layout behind new windows and crashed
# AeroSpace via issue #1311. Stock yabai could only approximate it from
# outside — `space --layout` accepts exactly bsp|stack|float, there is no
# plugin/hook/custom-layout API, and signals fire only AFTER tiling decisions.
# The fork adds the layout at the only place it can exist: inside the engine.
# ============================================================================
#
# SIP AUDIT (unchanged, re-verify against upstream CHANGELOG on every bump —
# the SIP line has been MOVING, in the right direction: 7.1.19 returned
# `space --focus`, 7.1.25 `window --space`). Everything this module uses is
# on the safe side: padding, ratio, balance, equalize, layout, warp, swap,
# window --focus/--display/--space, space --focus. enableScriptingAddition
# stays false and SIP stays on. Current sources — upstream renamed
# koekeishiya -> asmvik, old links redirect:
#     https://github.com/asmvik/yabai
#     curl -sL https://raw.githubusercontent.com/asmvik/yabai/master/CHANGELOG.md
#
# WHAT THIS COSTS versus AeroSpace, priced honestly:
#
#   * WORKSPACES ARE NATIVE macOS SPACES — create all ten BY HAND in Mission
#     Control (`space --create` needs SIP off) and macOS renumbers them if
#     reordered.
#   * KEYBINDINGS LIVE IN skhd, a second daemon.
#   * ACCESSIBILITY USED TO DIE ON EVERY REBUILD (new store path, ad-hoc
#     cdhash). Fixed by signedDir/tccSign below: the agents run re-signed
#     copies at a fixed path, so the grant is given ONCE.
#   * "DISPLAYS HAVE SEPARATE SPACES" MUST BE ON (set declaratively below;
#     needs a log out; does NOT roll back — nix-darwin defaults are
#     write-only).
#
# BINDINGS THAT DO NOT PORT from AeroSpace (unchanged): $modShift+COMMA/
# PERIOD (move workspace to other monitor — `space --display` is SIP-gated),
# the $mod+SEMICOLON service mode (no flatten, no close-all), and $mod+Q
# closes a TAB in apps where ⌘W is tab-scoped.
#
# THE MAINTENANCE BET, updated for the fork: yabai is one maintainer who
# shipped nine releases Jan–May 2026 with a deliberate run at SIP-enabled
# operation. The fork raises the stake — every upstream release now costs a
# rebase (usually trivial: the patch touches stable seams) and macOS 27 lands
# late 2026 with its usual breakage risk. The exit that keeps the layout
# without the fork is upstreaming it; the exit that abandons ship is Amethyst
# (JS getFrameAssignments API — read from docs, never driven). Against that,
# the fork DELETED every recurring bug source this module had: the harness.
#
# KEY TIERS ARE UNCHANGED from aerospace.nix, so muscle memory transfers:
#
#   cmd + alt + ctrl           -> $mod        select / focus
#   cmd + alt + ctrl + shift   -> $mod SHIFT  move
#
# PUNCTUATION IS GIVEN AS HEX VIRTUAL KEYCODES (skhd's `-` separator
# collides): 0x1B minus, 0x18 equal, 0x2C slash, 0x29 semicolon, 0x2B comma,
# 0x2F period.
#
# THE RUNBOOK — bringing this up from scratch, or after the fork changes:
#
#   1. In modules/hosts/mac-work/default.nix set `windowManager = "yabai";`,
#      then `rebuildhm`. Never import this AND aerospace.
#   2. GRANT ACCESSIBILITY ONCE to /usr/local/libexec/tcc-signed/yabai and
#      .../skhd (skhd may also need Input Monitoring). Never grant a /nix
#      path or /bin/sh. Survives rebuilds; only deleting /var/db/tcc-codesign
#      (the signing cert) invalidates it.
#   3. LOG OUT AND BACK IN (spans-displays, first setup only). If yabai seems
#      installed-but-dead, read /tmp/yabai_$USER.err.log — the launchd agent
#      now has a StandardErrorPath (set below), which the shell-snap era
#      lacked and badly missed. The classic message is
#      `yabai: 'display has separate spaces' is disabled! abort..`
#      AN EMPTY err LOG IS A DIFFERENT BUG: launchd never exec'd the binary
#      at all, because /nix was not mounted yet. `log show --predicate
#      'eventMessage CONTAINS "Missing executable"'` confirms it. The
#      waitForStore wrapper below is the fix; if it is ever removed, this is
#      the symptom that comes back.
#   4. CREATE THE TEN SPACES BY HAND in Mission Control. SPACE_SEL indices
#      are numbered ACROSS displays — check with
#        yabai -m query --spaces | jq '.[] | {index, display}'
#   5. VERIFY THE BASE CLAIMS, cheapest killer first:
#        yabai -m query --displays        # server answers
#        csrutil status                   # still enabled
#        yabai -m space --focus 2         # 7.1.19 claim
#        yabai -m window --space 2        # 7.1.25 claim
#   6. VERIFY THE FORK — none of this has been driven yet:
#        a. `yabai -m config layout` prints master_center (the default below).
#        b. One window on a fresh space: centred at half width, both quarters
#           empty, is-floating false:
#             yabai -m query --windows --space \
#               | jq -r '.[] | "\(.app) w=\(.frame.w) x=\(.frame.x) float=\(."is-floating")"'
#        c. Open windows up to eight. Column widths must hold (about
#           1275|2547|1273 on the ultrawide) with only the stacking changing:
#           1|1|1, 2|1|1, 2|1|2, 3|1|2, 3|1|3, 4|1|3. ODD counts are the ones
#           that catch ordering bugs.
#        d. Close back down to one. Every transition is ONE reflow, no
#           intermediate flashing — that is the fork's whole reason to exist;
#           if it flashes, something is calling flush before view_update.
#        e. $modShift+H/J/K/L a window between slots — layout holds, no keys
#           beyond the warp needed.
#        f. $mod+W (stack), open a window, $mod+I back — the three layouts
#           switch cleanly and legacy padding (from the shell-snap era, if
#           this machine ran it) is healed by the reset in the layout keys.
#        g. `yabai -m config center_ratio 0.45` — live one-pass reflow of
#           every master_center space; `0.5` puts it back.
#        h. Minimise + unminimise, cmd+H + reopen — yabai untiles/retiles
#           these itself now; the layout must follow with no extra machinery.
#   7. ROLLING BACK: windowManager = "aerospace" + rebuild. spans-displays
#      and the Ctrl+1..6 hotkey disables do NOT roll back (write-only
#      defaults); both are harmless under AeroSpace.
#
# TROUBLESHOOTING, in the order things have actually gone wrong:
#
#   * KEYS DO THE OLD THING, config provably right -> skhd serving its
#     boot-time parse. Structurally fixed below (mkForce plists the keymap by
#     store path), `skhd --reload` is the manual escape hatch.
#   * KEYS DO NOTHING AT ALL, yabai itself fine -> skhd's own grant died
#     (Accessibility, plus Input Monitoring). Read
#     /tmp/skhd_$USER.err.log — it exists for this, same as yabai's.
#   * yabai DEAD, `failed to connect to socket` -> read /tmp/yabai_$USER.err.log
#     (StandardErrorPath below). Accessibility grant and spans-displays are
#     the usual suspects, in that order.
#   * A WINDOW WILL NOT SHRINK and the space stalls -> app minimum size
#     (Firefox: 500px — unusable as a side column on the 1512px built-in,
#     fine on the ultrawide). Put such windows in the master slot.
#   * NEW WINDOWS PILE UP WEIRDLY ON A bsp SPACE -> leftover per-space
#     padding from the shell-snap era. Any layout key heals it (they all
#     reset padding), or by hand: yabai -m space --padding abs:8:8:8:8
#   * skhd CRASH-LOOPING -> stale /tmp/skhd_$USER.pid from an orphan.
{ ... }:
{
  flake.modules.darwin.yabai =
    { config, lib, pkgs, ... }:
    let
      # Same gap sizes as aerospace.nix and hyprland.nix, so the machines feel
      # the same. The fork reads these from the standard padding/gap config —
      # the layout arithmetic lives in view_master_center_update now.
      gapInner = 4;
      gapOuter = 8;

      mod = "cmd + alt + ctrl";
      modShift = "cmd + alt + ctrl + shift";

      # THE FORK: stock nixpkgs yabai (builds v7.1.25 from source, aarch64
      # included) + the master_center commit. See the header for the rebase
      # pipeline. Everything in this module must use THIS package — a stock
      # client would still work for most commands, but `space --layout
      # master_center` would be rejected by string parse, and mixing store
      # paths doubles the Accessibility-grant churn.
      yabaiPkg = pkgs.yabai.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ../../pkgs/yabai-master-center.patch ];
      });

      # WAIT FOR THE /nix MOUNT BEFORE exec'ing A STORE PATH. Not a nicety:
      # /nix is its own APFS volume, mounted by the org.nixos.darwin-store
      # DAEMON, while these two are user AGENTS — and on 2026-09-29 the agents
      # won that race by 1.1s. Measured, from `log show`:
      #
      #   08:50:37.845 E launchd [gui/501/org.nixos.yabai]:
      #       Missing executable detected. Executable: '/nix/store/...'
      #   08:50:37.857 E   the same for org.nixos.skhd
      #   08:50:38.955     service inactive: org.nixos.darwin-store
      #
      # THE FAILURE IS PERMANENT, which is the part that bites: launchd files
      # a missing executable as EX_CONFIG (78) — misconfiguration, not a
      # crash — so KeepAlive does NOT retry. The job parks at `spawn
      # scheduled` forever, `launchctl kickstart -k` HANGS on it (measured:
      # >120s, no return), and only bootout + bootstrap revives it. The
      # StandardErrorPath below is empty in this case because the process
      # never started, so the runbook's `'display has separate spaces' is
      # disabled` hunt sends you the wrong way: AN EMPTY err LOG MEANS
      # launchd NEVER exec'd THE BINARY.
      #
      # /bin/sh and /bin/wait4path are on the root volume and always present,
      # so launchd can always exec — the wait then happens inside a process
      # that exists. This is exactly what nix-darwin does for its OWN
      # daemons (activate-system: `/bin/sh -c "/bin/wait4path /nix/store &&
      # exec ..."`); it just does not do it for launchd.user.agents.
      #
      # The store paths stay embedded in the -c string, so the plist still
      # changes whenever the package or the config does — the skhd
      # keymap-reload property established below survives the wrapping.
      waitForStore = argv: [
        "/bin/sh"
        "-c"
        "/bin/wait4path /nix/store && exec ${lib.escapeShellArgs argv}"
      ];

      # STABLE TCC IDENTITY. An ad-hoc signed store binary gets a cdhash
      # designated requirement, so every rebuild (a nixpkgs bump alone does
      # it) kills the Accessibility grant, KeepAlive respawns into a prompt
      # loop, and System Settings collects one dead row per store path.
      # Activation copies each binary to a fixed path and re-signs it with a
      # persistent self-signed cert (pkgs/tcc-sign.sh, state in
      # /var/db/tcc-codesign — never delete it, or every grant dies once).
      # DR becomes `identifier X and certificate leaf = H"..."`: same path,
      # same DR, grant survives. Grant the paths under signedDir, not /nix.
      signedDir = "/usr/local/libexec/tcc-signed";
      skhdPkg = config.services.skhd.package;
      tccSign = pkgs.writeShellScript "tcc-sign" (builtins.readFile ../../pkgs/tcc-sign.sh);

      # REBUILT UPSTREAM'S yabairc EXPRESSION, byte for byte — INCLUDING the
      # extraConfig tail — because the forced ProgramArguments below needs the
      # path and nix-darwin keeps it in a module-private let. Identical content
      # means Nix hands back the identical store path, so nothing is
      # duplicated; if that ever stops being true the plist would point at a
      # second, equal file, which is harmless but worth noticing.
      #
      # THE extraConfig HALF IS NOT OPTIONAL. The signal registrations below
      # live there, and a copy of this expression that only walked
      # services.yabai.config would hand the plist a yabairc with NO SIGNALS
      # while `cat /etc/...`/the option value still showed them — the exact
      # "the config is correct but the daemon does the old thing" trap the skhd
      # keymap wiring further down exists to avoid.
      yabairc = pkgs.writeScript "yabairc" (
        lib.concatStringsSep "\n" (
          lib.mapAttrsToList (p: v: "yabai -m config ${p} ${toString v}")
            config.services.yabai.config
        )
        + lib.optionalString (config.services.yabai.extraConfig != "")
          ("\n" + config.services.yabai.extraConfig + "\n")
      );

      # DIRECTIONAL FOCUS THAT ALSO WORKS IN A STACK, for $mod+H/J/K/L.
      #
      # A stacked space has no geometry to navigate — every window sits
      # full-screen at the same origin (measured: three windows all 1496x848
      # at x=8) — so `window --focus south` finds nothing and the only route
      # is `--focus stack.next|stack.prev`, a different command rather than a
      # different argument. All four keys dispatch on the space type so that
      # whichever axis you reach for pages the stack.
      #
      # THE WRAP MATTERS. Measured: stack.next fails at the end of the stack
      # ("could not locate the next stacked window"); the fallback to
      # stack.first/stack.last cycles instead — verified 1->2->3->1 both ways.
      #
      # master_center spaces take the bsp path: their leaves have real
      # geometry, so directional focus just works. Windows STACKED INTO ONE
      # SLOT (via $modShift+Return) page with `--focus stack.next` the same
      # as in a stack space — unhandled here; focus into the slot and yabai's
      # own directional focus picks the top of the stack.
      focusDir = pkgs.writeShellApplication {
        name = "yabai-focus-dir";
        runtimeInputs = [
          yabaiPkg
          pkgs.jq
        ];
        text = ''
          DIR="$1"
          TYPE=$(yabai -m query --spaces --space | jq -r '.type')

          if [ "$TYPE" = "stack" ]; then
            case "$DIR" in
              north | west)
                yabai -m window --focus stack.prev 2>/dev/null \
                  || yabai -m window --focus stack.last 2>/dev/null || true
                ;;
              south | east)
                yabai -m window --focus stack.next 2>/dev/null \
                  || yabai -m window --focus stack.first 2>/dev/null || true
                ;;
            esac
          else
            # Fails at the edge of the layout, which is correct and should not
            # be reported as an error from a keypress.
            yabai -m window --focus "$DIR" 2>/dev/null || true
          fi
        '';
      };

      # RESET THE SPACE'S PADDING, then apply a layout. Every layout key goes
      # through this. The fork made the reset ALMOST vestigial — nothing sets
      # per-space padding any more — but it stays for two reasons: it heals
      # legacy padding left by the deleted shell snap on any space that ran
      # it (`space --padding` persists indefinitely), and it makes the layout
      # keys a full reset gesture, which is how they read.
      setLayout = name: layout: pkgs.writeShellApplication {
        inherit name;
        runtimeInputs = [ yabaiPkg ];
        text = ''
          yabai -m space --padding abs:${toString gapOuter}:${toString gapOuter}:${toString gapOuter}:${toString gapOuter}
          yabai -m space --gap abs:${toString gapInner}
          ${layout}
        '';
      };

      toStack = setLayout "yabai-to-stack" "yabai -m space --layout stack";
      toBsp = setLayout "yabai-to-bsp" "yabai -m space --layout bsp";
      toCenter = setLayout "yabai-to-center" "yabai -m space --layout master_center";

      # master_center <-> stack as a genuine toggle, for $mod+Y — the daily
      # pair, matching aerospace.nix's tiles<->accordion. bsp is the odd one
      # out now, reachable only via $modShift+W; if a space is in bsp, $mod+Y
      # returns it to master_center.
      layoutToggle = pkgs.writeShellApplication {
        name = "yabai-layout-toggle";
        runtimeInputs = [
          yabaiPkg
          pkgs.jq
        ];
        text = ''
          yabai -m space --padding abs:${toString gapOuter}:${toString gapOuter}:${toString gapOuter}:${toString gapOuter}
          yabai -m space --gap abs:${toString gapInner}
          # Keyed on master_center, NOT on stack: from bsp the toggle must
          # land on master_center (the daily layout), and a stack-keyed test
          # sent bsp to stack instead — measured live on 2026-08-19, the one
          # bug the first driving session found.
          CUR=$(yabai -m query --spaces --space | jq -r '.type')
          if [ "$CUR" = "master_center" ]; then
            yabai -m space --layout stack
          else
            yabai -m space --layout master_center
          fi
        '';
      };

      # ---- DOCK / UNDOCK RECOVERY -------------------------------------
      #
      # THE PROBLEM, measured on 2026-10-02 after ~3 days of plugging the
      # ultrawide in and out. yabai was alive the whole time (up 2d23h, exit
      # 0, empty err log) and skhd was delivering keys, but every move key
      # logged `could not locate a eastward managed window.` or `could not
      # locate the window to act on!`. Two distinct kinds of damage, both from
      # display changes:
      #
      #   1. STALE AX REFERENCES. Windows that lived on the external display
      #      came back with role/subrole EMPTY (a healthy managed window is
      #      always AXStandardWindow) and frames from the dead geometry —
      #      Ghostty was still 5104x1393 on a 1512x982 panel. yabai also filed
      #      Slack under space 1 when it was really on space 8. Such a window
      #      is listed by `query --windows` but is NOT in the space's bsp
      #      tree, so a space that looks like it holds three windows offers
      #      --warp exactly one, and every direction fails.
      #
      #      ONLY A RESTART CLEARS THIS. No layout command, no `space
      #      --balance` (which on master_center answers `cannot balance a
      #      non-managed space` — balance is bsp-only), nothing short of a
      #      fresh process re-querying the AX tree.
      #
      #   2. SPACES LEFT IN stack. A restart resets each space to the
      #      `layout` default, but only for spaces yabai rebuilds cleanly;
      #      measured across two restarts, spaces holding >=2 windows came
      #      back as stack while empty ones came back as master_center. stack
      #      has no geometry, so --warp cannot work there either — the first
      #      symptom and the one that looks like "yabai died".
      #
      # THE SHAPE OF THE FIX, and why it is split across three pieces:
      #
      #   display_added / display_removed signal   (registered in yabairc)
      #     -> trigger: launchctl kickstart of the agent below
      #       -> launchd runs yabai-display-resync  (NOT a child of yabai)
      #         -> settle, restart yabai, wait for the socket, sweep layouts
      #
      # launchd HAS TO OWN THE RESYNC. A signal action is a child of yabai, so
      # a script that restarts yabai from inside a signal is killing its own
      # parent and gets torn down mid-flight by the same kickstart -k. Routing
      # through an agent makes the restart survive it: `launchctl kickstart`
      # returns immediately, and the job runs in launchd's own tree.
      #
      # ONLY added/removed. display_changed fires on every focus move BETWEEN
      # displays, which is constant in normal use; display_moved/_resized
      # would catch a resolution change but have never been the failure here.
      resyncLabel = "org.nixos.yabai-display-resync";
      resyncPending = "/tmp/yabai-display-resync.pending";

      resyncTrigger = pkgs.writeShellApplication {
        name = "yabai-display-resync-trigger";
        text = ''
          # `wake` only acts on a resync that was deferred while asleep.
          if [ "''${1:-}" = wake ] && [ ! -e ${resyncPending} ]; then
            exit 0
          fi
          # kickstart WITHOUT -k: a resync already running is left alone,
          # which debounces the burst of signals a dock emits.
          exec /bin/launchctl kickstart "gui/$(id -u)/${resyncLabel}"
        '';
      };

      displayResync = pkgs.writeShellApplication {
        name = "yabai-display-resync";
        runtimeInputs = [
          yabaiPkg
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          # THE COOLDOWN IS A LOOP BREAKER, not an optimisation. If a future
          # macOS ever fires display_added for displays that already exist at
          # yabai startup, the chain below would be restart -> signal ->
          # restart forever. 30s of refusal makes that terminate.
          STAMP=/tmp/yabai-display-resync.stamp
          NOW=$(date +%s)
          if [ -r "$STAMP" ] && [ "$(( NOW - $(cat "$STAMP") ))" -lt 30 ]; then
            echo "resync: within cooldown, skipping"
            exit 0
          fi
          printf '%s' "$NOW" > "$STAMP"

          # macOS keeps moving windows between displays after the signal, and
          # restarting inside that window captures the same mess. A fixed
          # `sleep 4` was too short: 68 of 69 resyncs from 2026-10-23 to
          # 2026-11-17 still had windows without AX references after the retry.
          # Wait until window frames hold still for 3s (min 4s, cap 20s).
          settle() {
            local prev="" cur stable=0
            for i in $(seq 1 20); do
              sleep 1
              cur=$(yabai -m query --windows 2>/dev/null \
                | jq -c '[.[] | {id, display, frame}] | sort_by(.id)' 2>/dev/null || true)
              if [ -n "$cur" ] && [ "$cur" = "$prev" ]; then
                stable=$(( stable + 1 ))
              else
                stable=0
              fi
              prev=$cur
              if [ "$i" -ge 4 ] && [ "$stable" -ge 3 ]; then
                return 0
              fi
            done
          }
          settle

          # NEVER RESTART INTO SLEEP. Unplugging with the lid shut fires
          # display_removed and then clamshell-sleeps the machine ~5s later —
          # right on top of the restart. Measured 2026-10-08 17:29 and
          # 2026-10-09 15:38 (yabai started 15:38:12, Clamshell Sleep
          # 15:38:13): the new process got TRUNCATED --spaces JSON and NO AX
          # reference for ANY window, so nothing tiled or moved after wake.
          # Defer to the system_woke signal instead.
          if /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellCausesSleep" = Yes' \
            && /usr/sbin/ioreg -r -k AppleClamshellState -d 1 | grep -q '"AppleClamshellState" = Yes'; then
            touch ${resyncPending}
            rm -f "$STAMP"
            echo "resync: lid closed and about to sleep, deferring to wake"
            exit 0
          fi
          rm -f ${resyncPending}

          # A yabai started behind the lock screen gets no AX element for most
          # windows and never adopts them later. Measured 2026-12-15 08:05: lid
          # opened, resync restarted at the lock screen, 10 of 12 windows unmovable.
          locked() {
            [ "$(/usr/sbin/ioreg -n Root -d1 -a \
              | /usr/bin/plutil -extract IOConsoleUsers.0.CGSSessionScreenIsLocked raw -o - - 2>/dev/null)" = true ]
          }

          restart_and_sweep() {
            for _ in $(seq 1 900); do
              locked || break
              sleep 2
            done
            if locked; then
              touch ${resyncPending}
              echo "resync: still locked after 30m, deferring to wake" >&2
              exit 0
            fi

            # `|| true` because errexit must not skip the sweep below: kickstart
            # answers nonzero for a job that was already being torn down, and
            # the sweep is still the right thing to run afterwards.
            /bin/launchctl kickstart -k "gui/$(id -u)/org.nixos.yabai" || true

            # The socket outlives the process by a moment, so poll a real query
            # rather than sleeping a guessed amount.
            # Polls --spaces itself, not --displays: on 2026-10-08 a fresh yabai
            # answered --displays but returned TRUNCATED --spaces JSON, jq aborted
            # the script under errexit, and the sweep never ran.
            SPACES=""
            for _ in $(seq 1 40); do
              SPACES=$(yabai -m query --spaces 2>/dev/null | jq -er '.[].index' 2>/dev/null) && break
              SPACES=""
              sleep 0.25
            done
            if [ -z "$SPACES" ]; then
              touch ${resyncPending}
              echo "resync: spaces query never parsed, sweep skipped, retrying on wake" >&2
              exit 1
            fi

            # The sweep is what fixes damage (2). Per space rather than `config
            # layout`, which would also rewrite the global default and lose the
            # distinction between "the default" and "what this space is now".
            sweep "$SPACES"
            # Once is not enough: on 2026-11-17 a sweep ran 9s after restart
            # and spaces 1 and 2 were back in stack anyway.
            sleep 10
            sweep "$SPACES"
          }

          sweep() {
            printf '%s\n' "$1" | while read -r idx; do
              yabai -m space "$idx" --padding abs:${toString gapOuter}:${toString gapOuter}:${toString gapOuter}:${toString gapOuter} 2>/dev/null || true
              yabai -m space "$idx" --gap abs:${toString gapInner} 2>/dev/null || true
              yabai -m space "$idx" --layout master_center 2>/dev/null || true
            done
          }

          # A restart can itself cause damage (1). On 2026-10-08 the fresh
          # process came up while macOS was still shuffling windows and never
          # got an AX element for Slack's only window — listed, never tiled,
          # unmovable. Entries without an AX reference are windows the
          # WindowServer reports that yabai holds no struct for; most are
          # harmless ghosts beside an AX-backed sibling from the same pid. The
          # tell for a MISSED app is a pid owning such a window on a VISIBLE
          # space with no AX-backed window at all. Visible only, because yabai
          # does not reliably adopt windows on hidden spaces at startup, so
          # those would demand a retry that cannot help.
          missed_apps() {
            VISIBLE=$(yabai -m query --spaces 2>/dev/null | jq -c '[.[] | select(."is-visible") | .index]') || return 0
            yabai -m query --windows 2>/dev/null | jq -r --argjson vis "$VISIBLE" '
              group_by(.pid)[]
              | select(all(."has-ax-reference" | not))
              | select(any(."root-window" and .layer == "normal" and (.space as $s | $vis | index($s))))
              | .[0].app' 2>/dev/null || true
          }

          restart_and_sweep

          MISSED=$(missed_apps)
          if [ -n "$MISSED" ]; then
            echo "resync: no AX reference for $(echo "$MISSED" | paste -sd, -), restarting once more"
            sleep 12
            restart_and_sweep
            MISSED=$(missed_apps)
            [ -z "$MISSED" ] || echo "resync: still unmanaged after retry: $(echo "$MISSED" | paste -sd, -)" >&2
          fi

          echo "resync: done at $(date -Iseconds)"
        '';
      };

      # A new Firefox WINDOW, for $mod+B. Identical mechanism to the AeroSpace
      # module's newWindow and for the same reasons — `open -b` only ACTIVATES
      # a running Firefox, `--args --new-window` is dropped when the app is
      # already up, and `open -n` starts a rival instance that fights over the
      # profile lock — so the binary is run directly and Firefox's own remote
      # protocol hands the request to the running instance. The workspace
      # carry from aerospace.nix is NOT ported; whether the teleport happens
      # under real Space switching is unverified (see aerospace.nix's
      # new_window_here if it does).
      newWindow = pkgs.writeShellApplication {
        name = "firefox-new-window-yabai";
        text = ''
          APP=$(/usr/bin/osascript -e \
            'POSIX path of (path to application id "org.mozilla.firefox")')
          "$APP/Contents/MacOS/firefox" --new-window about:newtab
        '';
      };

      # HJKL, keeping the Hyprland spatial arrangement. yabai's directions are
      # compass points rather than left/down/up/right.
      directions = {
        h = "west";
        j = "south";
        k = "north";
        l = "east";
      };

      # 1..9 are Spaces of the same index; the 0 key takes Space 10, exactly as
      # $mod+0 does in hyprland.nix and aerospace.nix.
      workspaces = (map (n: {
        key = toString n;
        index = toString n;
      }) (lib.range 1 9))
      ++ [
        {
          key = "0";
          index = "10";
        }
      ];

      # skhd's config is one flat string, so the keymap is assembled as lines
      # rather than an attrset. `mod - key : command`.
      bind = m: k: cmd: "${m} - ${k} : ${cmd}";

      keymap = lib.concatStringsSep "\n" (
        [
          "# --- Directional focus and move -----------------------------------"
        ]
        ++ lib.mapAttrsToList (
          k: d: bind mod k "${lib.getExe focusDir} ${d}"
        ) directions
        # --warp re-inserts the window splitting its neighbour, which is the
        # move that matches AeroSpace's `move` on a tree. Under master_center
        # the fork re-arranges INSIDE the warp — no appended re-snap, which is
        # what the shell-snap era needed here because window_moved cannot be
        # hooked.
        ++ lib.mapAttrsToList (
          k: d: bind modShift k "yabai -m window --warp ${d}"
        ) directions

        ++ [
          ""
          "# --- Workspaces (REAL macOS Spaces — create all ten by hand) -------"
          # SPACE_SEL takes a MISSION CONTROL INDEX, numbered across ALL
          # displays rather than per display — check what you actually got
          # with `yabai -m query --spaces | jq '.[] | {index, display}'`.
        ]
        ++ map (w: bind mod w.key "yabai -m space --focus ${w.index}") workspaces
        # Follow the window to its new Space. The follow is a TRAILING
        # `--focus` FLAG, not a `^` prefix — `^` is RULE syntax and SPACE_SEL
        # rejects it (measured: every key died with exit 1 in the draft that
        # used it). `--focus` here is undocumented but verified live.
        ++ map (w: bind modShift w.key "yabai -m window --space ${w.index} --focus") workspaces

        ++ [
          ""
          "# --- Monitors ------------------------------------------------------"
          # U toggles the focused display and $modShift+U throws the window
          # there. `next` does not wrap, so these fall back to `first`; with
          # two displays that is exactly a toggle. STILL UNVERIFIED live, as
          # are the arrows below.
          (bind mod "u" "yabai -m display --focus next || yabai -m display --focus first")
          (bind modShift "u" "yabai -m window --display next --focus || yabai -m window --display first --focus")

          # Explicit directions on the arrows. The physical arrangement is
          # VERTICAL — Dell U4924DW above, built-in below — so down = laptop
          # and up = ultrawide. No wrap, deliberately.
          (bind mod "left" "yabai -m display --focus west")
          (bind mod "down" "yabai -m display --focus south")
          (bind mod "up" "yabai -m display --focus north")
          (bind mod "right" "yabai -m display --focus east")
          (bind modShift "left" "yabai -m window --display west --focus")
          (bind modShift "down" "yabai -m window --display south --focus")
          (bind modShift "up" "yabai -m window --display north --focus")
          (bind modShift "right" "yabai -m window --display east --focus")

          ""
          "# --- Layout --------------------------------------------------------"
          # The centred master, on I where the deleted rectangle.nix kept its
          # centreHalf and where the shell snap lived. A plain layout set now:
          # the fork maintains the layout itself, so the key is only ever
          # needed to ENTER the layout (or heal legacy padding, via the reset
          # in setLayout).
          (bind mod "i" (lib.getExe toCenter))

          # Flip the split the focused window sits in — bsp spaces only; the
          # fork rejects it on master_center (fixed geometry is the point).
          (bind mod "0x2C" "yabai -m window --toggle split")

          # master_center <-> stack, the "switch the whole layout" gesture
          # ($mod+Y, matching aerospace's tiles<->accordion). W/shift+W are
          # the explicit setters, with bsp demoted to the shift tier as the
          # escape hatch back to plain tiling.
          (bind mod "y" (lib.getExe layoutToggle))
          (bind mod "w" (lib.getExe toStack))
          (bind modShift "w" (lib.getExe toBsp))

          # Reset the tree on a bsp space — no meaning under master_center
          # (the fork rejects balance there; geometry is not tree-derived).
          (bind modShift "0x2C" "yabai -m space --balance")

          ""
          "# --- Window state --------------------------------------------------"
          # $mod+F toggles float — the ONLY float anywhere in this module, and
          # entirely manual. The layout never floats anything; that is the
          # point of all of this.
          (bind mod "f" "yabai -m window --toggle float")
          # yabai's own zoom, not macOS native fullscreen: stays in the tree,
          # un-zooms cleanly. The fork allows this on master_center (the zoom
          # target is the view root, whose area IS maintained); zoom-parent
          # stays bsp-only (internal-node areas are not).
          (bind modShift "f" "yabai -m window --toggle zoom-fullscreen")
          # yabai has no close command — this is the standard macOS close
          # chord sent onward, and ⌘W is per-app: in Firefox it closes the
          # TAB. Less destructive than AeroSpace's real `close`; swap to
          # `cmd + shift - w` if window-close semantics matter more.
          (bind mod "q" "${signedDir}/skhd -k 'cmd - w'")

          # DO NOT USE `yabai --restart-service` HERE — that drives yabai's
          # OWN plist (com.asmvik.yabai), not the nix-darwin agent, and at
          # worst starts a SECOND yabai. Address org.nixos.yabai directly.
          (bind modShift "r" "launchctl kickstart -k gui/$(id -u)/org.nixos.yabai")

          # $modShift+Return: arm the focused slot so the NEXT window JOINS IT
          # AS A STACK instead of taking a slot of its own — hy3:makegroup,
          # and the manual grouping gesture master_center is designed around
          # (a slot holds a stack; the column layout counts slots). This was
          # `--insert south` in the shell-snap era, where the direction
          # mattered to protect the centre; under the fork only `stack` is a
          # meaningful insert mode, since directions feed split decisions the
          # layout ignores.
          (bind modShift "return" "yabai -m window --insert stack")

          ""
          "# --- Resize --------------------------------------------------------"
          # bsp spaces only. On master_center the fork accepts these and then
          # reasserts canonical frames — a deliberate visual no-op; the column
          # widths are `config center_ratio`'s job.
          (bind mod "0x1B" "yabai -m window --resize right:-50:0")
          (bind mod "0x18" "yabai -m window --resize right:50:0")

          ""
          "# --- Launchers -----------------------------------------------------"
          # $mod Return -> ghostty and $mod B / $mod A -> browser, mirroring
          # both hyprland.nix and aerospace.nix. -n forces a new instance;
          # -a takes the app name because ghostty-bin is aliased into
          # /Applications/Nix Apps by the host. The Firefox "Work" container
          # launcher is deliberately not ported — see aerospace.nix's
          # workContainer for the graveyard of attempts.
          (bind mod "return" "open -na Ghostty")
          (bind mod "b" (lib.getExe newWindow))
          (bind mod "a" "open -b org.mozilla.firefox https://claude.ai")

          ""
          "# --- Misc ----------------------------------------------------------"
          # workspace-back-and-forth: SPACE_SEL includes `recent`, a
          # one-for-one port of AeroSpace's $mod+Tab.
          (bind mod "tab" "yabai -m space --focus recent")
          ""
        ]
      );
    in
    {
      # SIP STAYS ON. enableScriptingAddition would need `csrutil disable`
      # from recovery, and nothing this module uses — INCLUDING the fork's
      # layout, which lives entirely in the tiling pipeline — is on the far
      # side of that line. Stated explicitly so turning it on is a
      # deliberate, reviewable act.
      services.yabai = {
        enable = true;
        package = yabaiPkg;
        enableScriptingAddition = false;

        config = {
          # THE FORK'S LAYOUT IS THE DEFAULT. Every user space starts as (and
          # returns to, via $mod+I / $mod+Y) the centred master. bsp remains
          # reachable on $modShift+W.
          layout = "master_center";

          # The master's fraction of available width (fork-added; see the
          # header). 0.5 reproduces the shell-snap era's measured geometry;
          # hyprland.nix runs the same layout at mfact = 0.45.
          center_ratio = "0.5";

          # Gaps, matching aerospace.nix and hyprland.nix.
          top_padding = gapOuter;
          bottom_padding = gapOuter;
          left_padding = gapOuter;
          right_padding = gapOuter;
          window_gap = gapInner;

          # Off, matching aerospace.nix's focus-follows-mouse.enabled = false.
          # Flip to "autoraise" for Hyprland parity (input.follow_mouse = 1).
          focus_follows_mouse = "off";
          # The analogue of aerospace.nix's on-focused-monitor-changed =
          # move-mouse monitor-lazy-center.
          mouse_follows_focus = "on";

          # New windows become the second child — they open after the window
          # they split rather than displacing it. Under master_center this is
          # what makes a new window take the NEXT slot after the focused one
          # (leaf order is slot order).
          window_placement = "second_child";
          split_ratio = 0.5;
          # Off: auto_balance re-equalises bsp ratios on every open/close.
          # Irrelevant to master_center (which ignores ratios) but it would
          # still churn bsp spaces.
          auto_balance = "off";

          # fn as the drag modifier keeps the mouse bindings off the four-
          # modifier tiers above.
          mouse_modifier = "fn";
          mouse_action1 = "move";
          mouse_action2 = "resize";
          mouse_drop_action = "swap";

          # Everything below needs the scripting addition and is left at its
          # inert value ON PURPOSE — with SIP enabled yabai ignores or errors
          # on them.
          window_shadow = "on";
          window_opacity = "off";
        };

        # DOCK / UNDOCK RECOVERY — see the resync block in the let above for
        # the measured damage these two repair. This lands in the SAME yabairc
        # the forced ProgramArguments points at only because the yabairc
        # expression up there replicates the extraConfig tail; keep them in
        # step.
        #
        # The action is a store path, so editing it changes yabairc, which
        # changes the plist — the keymap-reload property, applied to signals.
        extraConfig = ''
          yabai -m signal --add label=resync_display_added \
            event=display_added \
            action="${resyncTrigger}/bin/yabai-display-resync-trigger"
          yabai -m signal --add label=resync_display_removed \
            event=display_removed \
            action="${resyncTrigger}/bin/yabai-display-resync-trigger"
          yabai -m signal --add label=resync_system_woke \
            event=system_woke \
            action="${resyncTrigger}/bin/yabai-display-resync-trigger wake"
        '';
      };

      # THE RESYNC AGENT. RunAtLoad/KeepAlive both off: it exists purely to be
      # a launchd-owned target for `launchctl kickstart`, so that restarting
      # yabai does not kill the thing doing the restarting. Its own log is the
      # first place to look when a dock cycle did not heal — the script echoes
      # both the cooldown skip and the completion.
      launchd.user.agents.yabai-display-resync.serviceConfig = {
        ProgramArguments = [ "${displayResync}/bin/yabai-display-resync" ];
        RunAtLoad = false;
        KeepAlive = false;
        StandardErrorPath = "/tmp/yabai-display-resync.err.log";
        StandardOutPath = "/tmp/yabai-display-resync.out.log";
      };

      # THE ERROR LOG THE SHELL-SNAP ERA WISHED FOR. Without it, a yabai that
      # aborts at startup (spans-displays off, dead Accessibility grant after
      # a store-path change — i.e. after every patch edit) is invisible: the
      # agent sits at `spawn scheduled` and every command says `failed to
      # connect to socket`. Now the reason is one cat away.
      launchd.user.agents.yabai.serviceConfig.ProgramArguments = lib.mkForce (
        waitForStore [ "${signedDir}/yabai" "-c" "${yabairc}" ]
      );
      launchd.user.agents.yabai.serviceConfig.EnvironmentVariables.TCC_SIGNED_FROM = "${yabaiPkg}";
      launchd.user.agents.yabai.serviceConfig.ThrottleInterval = 30;

      launchd.user.agents.yabai.serviceConfig.StandardErrorPath =
        "/tmp/yabai_jevin.err.log";
      launchd.user.agents.yabai.serviceConfig.StandardOutPath =
        "/tmp/yabai_jevin.out.log";

      # A HARD REQUIREMENT, not a preference: yabai aborts at startup without
      # it. THE POLARITY IS INVERTED relative to the UI — this key is "one
      # space SPANS all displays", so false means "Displays have separate
      # Spaces" CHECKED. Needs a log out (the window server reads it at
      # session start) and does NOT roll back (nix-darwin defaults are
      # write-only); to undo by hand:
      #   defaults write com.apple.spaces spans-displays -bool true
      system.defaults.spaces.spans-displays = false;

      # Was found OFF (set by hand, not by nix): Dock clicks and link opens
      # activated the app but stayed on the current Space.
      system.defaults.NSGlobalDomain.AppleSpacesSwitchOnActivate = true;

      # yabai has no hotkeys of its own, so skhd is not optional here.
      services.skhd = {
        enable = true;
        skhdConfig = keymap;
      };

      # MAKE THE skhd AGENT'S PLIST DEPEND ON THE KEYMAP — the whole fix for
      # "the config is correct but the keys do the old thing".
      #
      # skhd parses its config ONCE, at startup, and nix-darwin reloads an
      # agent only when its PLIST changes. Upstream points skhd at
      # /etc/skhdrc — a stable path, so the plist never changes and edits
      # never land (observed live: a provably-correct /etc/skhdrc while the
      # keys ran a previous build). Pointing -c at a store path adopts the
      # yabai module's behaviour: keymap edit -> new store path -> plist
      # differs -> nix-darwin unload/load -> skhd re-reads. services.skhd
      # stays enabled so /etc/skhdrc is still written — it is the obvious
      # place to inspect the live keymap, and an empty skhdConfig would drop
      # -c entirely.
      launchd.user.agents.skhd.serviceConfig.ProgramArguments = lib.mkForce (
        waitForStore [
          "${signedDir}/skhd"
          "-c"
          "${pkgs.writeText "skhdrc" keymap}"
        ]
      );
      launchd.user.agents.skhd.serviceConfig.EnvironmentVariables.TCC_SIGNED_FROM = "${skhdPkg}";
      launchd.user.agents.skhd.serviceConfig.ThrottleInterval = 30;

      system.activationScripts.extraActivation.text = ''
        echo "signing yabai + skhd into ${signedDir}..." >&2
        HOME=/var/root TCC_SIGN_OUT=${signedDir} ${tccSign} \
          yabai ${yabaiPkg}/bin/yabai \
          skhd ${skhdPkg}/bin/skhd \
          || echo "warning: tcc-sign failed; yabai/skhd may be stale or missing" >&2
      '';

      # THE SAME LOG yabai GOT, for the same reason: skhd's own failures (a
      # keymap that will not parse, a dead Accessibility/Input Monitoring
      # grant after a store-path change) are otherwise completely silent —
      # the agent looks healthy and the keys just do nothing.
      launchd.user.agents.skhd.serviceConfig.StandardErrorPath =
        "/tmp/skhd_jevin.err.log";
      launchd.user.agents.skhd.serviceConfig.StandardOutPath =
        "/tmp/skhd_jevin.out.log";

      # DISABLE macOS'S OWN Ctrl+1..6 DESKTOP SWITCHING, so the meh key
      # (⌃⌥⌘ + 1..0) is the only way to change workspace. These were bound by
      # the retired darwin.macSpaces module and nix-darwin defaults are
      # write-only, so they were still live years later (measured: ids
      # 118..123 enabled with modifier 262144 on keys 1..6).
      #
      # `-dict-add` IS LOAD-BEARING: it merges into AppleSymbolicHotKeys. Do
      # NOT `defaults delete` or plain-write the whole dict — that wipes
      # EVERY system hotkey. The full `value` dict is restated because
      # -dict-add replaces the entry wholesale; dropping `value` would show
      # the shortcut as unassigned rather than unchecked.
      #
      # LIKE spans-displays, THIS DOES NOT ROLL BACK. Restore via System
      # Settings -> Keyboard -> Shortcuts -> Mission Control ->
      # "Restore Defaults".
      system.activationScripts.postActivation.text =
        let
          user = config.system.primaryUser;
          # id, ASCII of the digit, virtual keycode. Note 5 and 6 are keycodes
          # 23 and 22 — NOT sequential, which is why these are listed rather
          # than computed.
          desktopHotkeys = [
            { id = 118; ascii = 49; code = 18; }
            { id = 119; ascii = 50; code = 19; }
            { id = 120; ascii = 51; code = 20; }
            { id = 121; ascii = 52; code = 21; }
            { id = 122; ascii = 53; code = 23; }
            { id = 123; ascii = 54; code = 22; }
          ];
          disable = h: ''
            sudo --user=${user} -- defaults write com.apple.symbolichotkeys \
              AppleSymbolicHotKeys -dict-add ${toString h.id} \
              '{enabled = 0; value = {parameters = (${toString h.ascii}, ${toString h.code}, 262144); type = standard;};}' \
              || true
          '';
        in
        ''
          echo "disabling macOS Ctrl+1..6 desktop switching..." >&2
          ${lib.concatMapStrings disable desktopHotkeys}
          sudo --user=${user} -- /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
            >/dev/null 2>&1 || true

          # NO EXPLICIT skhd RELOAD HERE, deliberately — the mkForce'd plist
          # above makes nix-darwin's own activation do the reload when the
          # keymap changes. A belt-and-braces step that never fires is
          # indistinguishable from one that does not work.
        '';

      # The FORK on PATH so the `yabai -m` client parses master_center. The
      # client needs no grant; only the signedDir copies do.
      environment.systemPackages = [ yabaiPkg ];
    };
}
