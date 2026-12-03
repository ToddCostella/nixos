# herdr-app — the Herdr DESKTOP app (native GUI), packaged from upstream's
# prebuilt Linux tarball.
#
# This is NOT the herdr terminal multiplexer already in home/todd-base.nix.
# They are different programs from different repos, each with its own server,
# and upstream's docs are explicit that the two do NOT share agents:
#
#   herdr      (ogulcancelik/herdr) — TUI, pinned as a flake input, prefix alt+a
#   herdr-app  (herdrdev/herdr-app) — native desktop GUI, this file
#
# WHY PACKAGED HERE rather than as a flake input: herdr-app ships no flake.nix
# and publishes no GitHub releases. Upstream's only install path is
#   curl -fsSL https://releases.herdr.dev/app/install.sh | sh
# which drops files into ~/.local/{bin,share} — imperative state this repo
# exists to avoid. But the installer pulls a plain tarball whose SHA256 is
# published in a manifest, so it can be fetched reproducibly instead.
#
# UPDATING: read https://releases.herdr.dev/app/latest.json for the current
# version + sha256, then bump both below. The manifest is the same source
# upstream's installer reads, so the hash is theirs, not one we invented:
#
#   curl -fsSL https://releases.herdr.dev/app/latest.json
#
# The binary is a prebuilt x86_64 ELF, so it needs autoPatchelf to find
# libraries in the Nix store. It is NOT built from source (that would need
# pinned Rust 1.95.0 + Zig 0.16.0 and a vendored dep tree).
{ pkgs, lib, ... }:
let
  version = "0.1.18";

  herdr-app = pkgs.stdenv.mkDerivation {
    pname = "herdr-app";
    inherit version;

    src = pkgs.fetchurl {
      url = "https://releases.herdr.dev/app/${version}/herdr-app-linux-x86_64.tar.gz";
      # From upstream's own manifest (app/latest.json), not computed locally.
      hash = "sha256-ihHt153UCzSfcobPUZELYuIRNtr48DAFqf0sTcWDD4M=";
    };

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.makeWrapper
      pkgs.copyDesktopItems
    ];

    # Direct DT_NEEDED entries of the shipped binary: libxcb, libxkbcommon,
    # libgcc_s, libm, libc. The GPU/Wayland stack is dlopen'd at runtime, so
    # it goes in LD_LIBRARY_PATH via the wrapper below instead.
    buildInputs = with pkgs; [
      libxcb
      libxkbcommon
      stdenv.cc.cc.lib
    ];

    desktopItems = [
      (pkgs.makeDesktopItem {
        name = "herdr-app";
        desktopName = "Herdr";
        comment = "Native app for running coding agents";
        exec = "herdr-app %U";
        icon = "herdr-app";
        categories = [ "Development" "Utility" ];
        terminal = false;
      })
    ];

    # Upstream ships a plain directory, no build system.
    dontBuild = true;
    dontConfigure = true;

    installPhase = ''
      runHook preInstall

      # NB: stdenv already unpacked into herdr-app/ and made it the source
      # root, so these are bare filenames — not herdr-app/herdr-app.
      install -Dm755 herdr-app "$out/libexec/herdr-app/herdr-app"
      install -Dm644 herdr-app.svg \
        "$out/share/icons/hicolor/scalable/apps/herdr-app.svg"
      install -Dm644 LICENSE              "$out/share/doc/herdr-app/LICENSE"
      install -Dm644 THIRD-PARTY-NOTICES "$out/share/doc/herdr-app/THIRD-PARTY-NOTICES"

      runHook postInstall
    '';

    # Vulkan, Wayland and X11 libs are loaded with dlopen() at runtime, so
    # autoPatchelf cannot see them — they must be on the loader path. Upstream
    # requires "a desktop session and a working Vulkan driver".
    postFixup = ''
      makeWrapper "$out/libexec/herdr-app/herdr-app" "$out/bin/herdr-app" \
        --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath (with pkgs; [
          vulkan-loader
          wayland
          libxkbcommon
          libx11
          libxcursor
          libxi
          libxrandr
          libxcb
        ])}"
    '';

    meta = with lib; {
      description = "Herdr desktop app — native GUI for running coding agents";
      homepage = "https://github.com/herdrdev/herdr-app";
      license = licenses.asl20;
      platforms = [ "x86_64-linux" ];
      mainProgram = "herdr-app";
      # Prebuilt upstream binary, not built from source.
      sourceProvenance = with sourceTypes; [ binaryNativeCode ];
    };
  };
in
{
  environment.systemPackages = [ herdr-app ];

  # Personal herdr-app customisations, kept in ../herdr-app/ (see its README).
  #
  # mkOutOfStoreSymlink, NOT a plain `source = ./...`: the app edits and
  # hot-reloads its own config folder (agents are meant to change it by editing
  # files, and it rewrites gpui-kit.d.ts / jsconfig.json inside each mod on every
  # start). A /nix/store copy would be read-only and every tweak would need a
  # rebuild. This links straight to the checkout instead, so edits stay live and
  # show up as git diffs.
  #
  # Only paths we OWN are linked. ~/.config/herdr-app also holds Herdr's shipped
  # mods/layouts and AGENTS.md (overwritten on every start) and runtime state
  # (shared.json, view.json, layouts/.state/) — never link those.
  #
  # force: the targets existed as hand-made files/links before this was
  # declared; replace them rather than leaving .hm-backup copies the app would
  # try to load as a mod.
  home-manager.users.todd = { config, ... }:
    let
      repo = "${config.home.homeDirectory}/nixos-config/herdr-app";
      link = p: {
        source = config.lib.file.mkOutOfStoreSymlink "${repo}/${p}";
        force = true;
      };
    in
    {
      xdg.configFile."herdr-app/mods/spaces-img" = link "mods/spaces-img";
      xdg.configFile."herdr-app/mods/tabs-plus" = link "mods/tabs-plus";
      xdg.configFile."herdr-app/mods/jira" = link "mods/jira";
      xdg.configFile."herdr-app/layouts/main-img.json" = link "layouts/main-img.json";
    };
}
