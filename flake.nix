{
  description = "Jevin's Home Manager configuration";

  inputs = {
    # ─────────────────────────────────────────────────────────────────────────
    # When bumping `nixpkgs`, bump `nixvim` in lockstep (its nixos-render-docs
    # patch goes stale and fails to apply against a newer nixpkgs).
    #
    # HISTORY (2026-07-27): nixpkgs 26.11 made evaluating x86_64-darwin a hard
    # throw. That briefly broke our eval — NOT via home-manager as first
    # suspected, but via bun2nix (pulled in by `hunk` and `pi-mono`): its
    # nixpkgs follows ours, and building its packages forces its flake-parts
    # `perSystem` for every system in its `systems` input, which defaulted to
    # nix-systems/default (includes x86_64-darwin). Fixed consumer-side by
    # pointing those `systems` inputs at nix-systems/triplet (see the
    # `nix-systems-triplet` input and the follows on hunk/pi-mono below).
    # ─────────────────────────────────────────────────────────────────────────
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # devenv on darwin only. nixpkgs-unstable moved cachix to 1.12.1, which
    # Hydra has not built for aarch64-darwin — devenv then drags a ~1h GHC build
    # into every mac-work rebuild. Linux keeps devenv from `nixpkgs` (cached). This older pin resolves to cachix 1.12.0, which IS
    # cached. Drop this input (and the override in modules/shell/cli.nix) once
    # `nix path-info --store https://cache.nixos.org` finds our cachix again.
    nixpkgs-devenv.url = "github:NixOS/nixpkgs/d2f67949798825fe853f7c5d0492b8bf016d3f88";

    # nixpkgs-p14s-clean — the nixpkgs behind lenovo-p14s generation 378, the last
    # build that ran 17 days (2026-09-06 → 09-23, 82 suspends, 221 DPMS cycles)
    # without a hard freeze. Used ONLY for boot.kernelPackages and linux-firmware
    # on the P14s (see modules/hardware/lenovo-p14s.nix for the forensics). It
    # gives kernel 7.2.2 + linux-firmware 20260810 (DCN 3.5 DMCUB 0.1.68).
    # Cost: the P14s kernel stops getting security updates until this is dropped.
    # TODO: drop this input when the tracked issues in lenovo-p14s.nix close.
    nixpkgs-p14s-clean.url = "github:NixOS/nixpkgs/d2f67949798825fe853f7c5d0492b8bf016d3f88";
    # zotero on lenovo-p14s. nixos-unstable 55bfb4d moved zotero to 10.0.4, built
    # against firefox-esr 153.5.0esr; its build script aborts patching
    # ActorManagerParent.sys.mjs ("AboutTranslations ... not found"), so Hydra
    # has no binary and every rebuild compiles zotero from source, then fails.
    # This is the nixpkgs from before the 2026-10-16 bump (zotero 10.0.2).
    # Drop this input (and the override in modules/apps/linux-desktop.nix) once
    # zotero from `nixpkgs` builds again.
    nixpkgs-zotero.url = "github:NixOS/nixpkgs/e158d9ed9b51c98974c5e66e1ba1c9e0255fecaa";
    # nixpkgs-herdr-desktop: nixos-unstable as of 2026-12-18, for herdr-desktop
    # 0.1.21 + herdr-core 0.1.23. `nixpkgs` above is locked at 2026-11-29 with
    # herdr-desktop 0.1.15, which lacks the `checking` mod API the Estro mods
    # (better-sidebar/tabs/files/changes) import. Both are on cache.nixos.org.
    # Drop this input (and the override in modules/dev/herdr-desktop.nix) once
    # `nixpkgs` is bumped past herdr-desktop 0.1.16.
    nixpkgs-herdr-desktop.url = "github:NixOS/nixpkgs/23bf3288d87fd6d46b0f2ef6e7050b770839f5d6";
    home-manager.url = "github:nix-community/home-manager/master";

    # macOS system management (mac-work host). Runs with nix.enable = false —
    # Nix itself is owned by the Determinate nix-installer here, so nix-darwin
    # manages the system (and the /Applications/Nix Apps Spotlight aliaser)
    # without touching the Nix installation. See modules/hosts/mac-work.
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Dendritic pattern infrastructure
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    import-tree.url = "github:vic/import-tree";

    nixos-hardware.url = "github:NixOS/nixos-hardware";
    # Upstream stylix. Its master still declares release 26.11 while nixos-unstable
    # is 27.05, so it warns about a version mismatch until upstream bumps
    # stylix/release.nix; then `nix flake update stylix` clears it. The neomutt theming
    # the old mputz86/neomutt fork provided is reimplemented in modules/apps/mutt.nix
    # as a small home-manager module sourcing a base16-rendered muttrc, so no fork
    # is needed — see that file and modules/apps/base16-stylix.muttrc.mustache.
    stylix = {
      url = "github:danth/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    neomutt-gmail = {
      url = "github:jevy/neomutt-for-gmail";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    spicetify-nix.url = "github:Gerg-L/spicetify-nix";
    sops-nix.url = "github:Mic92/sops-nix";
    deploy-rs.url = "github:serokell/deploy-rs";
    deploy-rs.inputs.nixpkgs.follows = "nixpkgs";
    disko.url = "github:nix-community/disko";
    disko.inputs.nixpkgs.follows = "nixpkgs";

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mcp-servers-nix = {
      url = "github:natsukium/mcp-servers-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    hunk = {
      url = "github:modem-dev/hunk";
      inputs.nixpkgs.follows = "nixpkgs";
      # See x86_64-darwin note at the top of `inputs`
      inputs.bun2nix.inputs.systems.follows = "nix-systems-triplet";
    };
    nix-systems-triplet.url = "github:nix-systems/triplet";

    # qmd — on-device hybrid search (BM25 + vector) over the Obsidian vault.
    #
    # Deliberately NOT following our nixpkgs. Upstream's flake builds
    # node_modules as a fixed-output derivation via `bun install`, with the
    # hash pinned per-system in its own flake.nix. Repointing nixpkgs changes
    # the bun version, which can change the resolved tree and break that FOD
    # hash — a failure we cannot fix from this side without patching upstream.
    # The cost is a second nixpkgs in the lock; the benefit is that `nix flake
    # update qmd` just works.
    #
    # Replaced a hand-rolled pkgs/qmd.nix (buildNpmPackage + a generated
    # package-lock.json, since upstream ships none). Upstream added a proper
    # flake, so that whole workaround is gone. See modules/dev/qmd.nix for the
    # one patch we still apply on top (Vulkan).
    qmd.url = "github:tobi/qmd/40fb36f4adc92849ac607e8e76941eabad6e84be";

    # herdr — terminal workspace manager for AI coding agents. Not in nixpkgs;
    # upstream's flake exposes packages only (no home-manager module), so
    # modules/dev/herdr.nix wires it up by hand.
    herdr = {
      url = "github:herdrdev/herdr";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # tuicr — PR review TUI (a herdr-pickr reviewer backend, also useful alone).
    tuicr = {
      url = "github:agavra/tuicr";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # herdr-pickr — herdr plugin: Ctrl+click a PR/MR link → pick a reviewer.
    # A plain script directory (bash + a TOML manifest), not a flake.
    herdr-pickr = {
      url = "github:tomasvarga/herdr-pickr";
      flake = false;
    };
    # herdr-hunk — herdr plugin: an fzf picker that opens any diff (working
    # tree, staged, a commit, a range, a stash) in a hunk pane. A plain script
    # directory (bash + a TOML manifest) with no build hook at all, so
    # pkgs/herdr-hunk.nix just stages it. Replaced herdr-reviewr — see the
    # "Why hunk, not reviewr" note in modules/dev/herdr.nix.
    #
    # Unpinned: upstream ships no tags (0.1.1 lives only in the manifest), so
    # there is nothing to pin to. `nix flake update herdr-hunk` moves it.
    herdr-hunk = {
      url = "github:JacquesvanWyk/herdr-hunk";
      flake = false;
    };
    typing-analysis = {
      url = "github:jevy/typing-analysis";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # task-snapshot — scoring and ranking over the Obsidian task notes.
    #
    # PRIVATE, and reached over ssh on purpose: its config module carries
    # personal content that does not belong in a public repo. That content sat
    # in THIS repo until 2026-09-26; the history was rewritten the same day.
    # The private repo's own README says what and why.
    #
    # The consequence to know about: this flake no longer evaluates without
    # read access to that repo. Nothing but my own machines evaluates it.
    task-snapshot = {
      url = "git+ssh://git@github.com/jevy/task-snapshot";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    typestream = {
      url = "github:typestreamio/typestream/v0.3.6";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # solidcraft: Rust-native parametric 3D CAD app. Not in nixpkgs. Its
    # package is a plain buildRustPackage off Cargo.lock (no FOD hash that a
    # different nixpkgs could break), so it follows ours. No binary cache:
    # the first build compiles it from source. Installed in
    # modules/desktop/apps.nix. Pinned to a release tag: bump the tag to upgrade.
    solidcraft = {
      url = "github:tangency-labs/solidcraft/v0.42.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    pi-mono.url = "github:lukasl-dev/pi-mono.nix";
    # See x86_64-darwin note at the top of `inputs`
    pi-mono.inputs.bun2nix.inputs.systems.follows = "nix-systems-triplet";

};

  outputs = inputs:
    inputs.flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ (inputs.import-tree ./modules) ];
    };
}
