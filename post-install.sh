#!/bin/sh

# Phase 2 of 2. Run after install.sh, a reboot, and connecting Wi-Fi
# (NetworkManager with iwd): installs the apps and fonts from
# packages/post-install, the Flathub apps, JetBrainsMono Nerd Font, yazi
# plugins, Zed, and sway-overview. Run as your normal user, ideally in a terminal inside Sway.
# Every step is safe to rerun.
#
# Ends by running ./check.sh, which inside Sway also checks the session.

set -eu
cd "$(dirname "$0")"
# shellcheck source=lib.sh
. ./lib.sh

preflight() {
  require_user
  # Phase 1 must be complete: its packages, the dotfiles, and the network.
  missing=$(missing_packages packages/install/*.txt packages/network.txt)
  [ -z "$missing" ] || die "base packages missing ($missing); run ./install.sh first"
  [ -d "$DOTFILES_DIR" ] || die "$DOTFILES_DIR missing; run ./install.sh first"
  for s in iwd NetworkManager; do
    service_enabled "$s" ||
      die "$s is not enabled; run ./install.sh first, then reboot"
  done
  keep_sudo
}

packages() {
  log "Updating the system"
  # A partial update can break shared libraries, so update before installing.
  sudo xbps-install -Syu xbps ||
    die "cannot reach the repositories; connect Wi-Fi in Noctalia or with nmtui and rerun"
  sudo xbps-install -Syu

  log "Installing apps and fonts"
  # shellcheck disable=SC2046 # one word per package
  sudo xbps-install -y $(list packages/post-install/*.txt)
  fc-cache -f
}

# Void only packages this font inside nerd-fonts-ttf (7.7 GB installed). foot,
# Neovide, and Zed use it. To update, change the version and take the checksum
# from SHA-256.txt in the same release.
NERD_FONTS_VERSION=v3.5.1
JETBRAINS_SHA256=04d5e8f903693f9dd13e16f867e994834e681eb3c72c0d337a770dcda09010cf

install_font() {
  font_dir=$HOME/.local/share/fonts/JetBrainsMonoNerdFont
  # .version is written last, so an interrupted install is repeated.
  if [ "$(cat "$font_dir/.version" 2>/dev/null)" = "$NERD_FONTS_VERSION" ]; then
    return 0
  fi
  log "Installing JetBrainsMono Nerd Font $NERD_FONTS_VERSION"
  font_archive=$(mktemp)
  curl -fL --retry 3 -o "$font_archive" \
    "https://github.com/ryanoasis/nerd-fonts/releases/download/$NERD_FONTS_VERSION/JetBrainsMono.tar.xz"
  echo "$JETBRAINS_SHA256  $font_archive" | sha256sum -c - >/dev/null ||
    die "JetBrainsMono checksum mismatch: $font_archive"
  rm -rf "$font_dir"
  mkdir -p "$font_dir"
  # Skip the proportional and no-ligature variants.
  tar -xJf "$font_archive" -C "$font_dir" --exclude='*Propo-*' --exclude='*MonoNL*'
  echo "$NERD_FONTS_VERSION" >"$font_dir/.version"
  rm -f "$font_archive"
  fc-cache -f
}

yazi_plugins() {
  log "Installing yazi plugins from package.toml"
  ya pkg install
}

install_zed() {
  if command -v zed >/dev/null || [ -x "$HOME/.local/bin/zed" ]; then
    return 0
  fi
  log "Installing Zed"
  # Download fully first so a broken transfer never runs half a script.
  zed_installer=$(mktemp)
  curl -fL --retry 3 -o "$zed_installer" https://zed.dev/install.sh
  ZED_CHANNEL=stable sh "$zed_installer"
  rm -f "$zed_installer"
}

# Super+O in the Sway config. To update, change the commit and rerun.
OVERVIEW_REPO=https://github.com/simple-sketch/sway-overview
OVERVIEW_COMMIT=8ec597327a400f067de34ded7b5b3b94609baab2

install_overview() {
  overview_bin=$HOME/.local/bin/sway-overview
  overview_mark=$HOME/.local/share/sway-overview/commit
  # --help fails when a library it needs has changed: rebuild then too.
  if [ "$(cat "$overview_mark" 2>/dev/null)" = "$OVERVIEW_COMMIT" ] &&
    "$overview_bin" --help >/dev/null 2>&1; then
    return 0
  fi
  log "Building sway-overview $OVERVIEW_COMMIT"
  overview_src=$(mktemp -d)
  git clone -q "$OVERVIEW_REPO" "$overview_src"
  git -C "$overview_src" checkout -q --detach "$OVERVIEW_COMMIT"
  make -C "$overview_src" -j"$(nproc)"
  install -Dm755 "$overview_src/build/sway-overview" "$overview_bin"
  mkdir -p "${overview_mark%/*}"
  echo "$OVERVIEW_COMMIT" >"$overview_mark"
  rm -rf "$overview_src"
}

flatpaks() {
  log "Setting up Flathub"
  sudo flatpak remote-add --system --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  apps=$(list flatpak.txt)
  [ -n "$apps" ] || return 0
  log "Installing Flatpak apps"
  # shellcheck disable=SC2086 # one word per app
  sudo flatpak install --system --assumeyes flathub $apps
}

[ $# -eq 0 ] || die "usage: $0 (to only check the setup, run ./check.sh)"
preflight
packages
flatpaks
# The rest needs no root, and Zed's installer is not pinned.
drop_sudo
install_font
yazi_plugins
install_zed
install_overview
log "Everything is installed; enter your password again for the final checks"
./check.sh || die "installed, but the checks failed or did not run (see above); fix that and run ./check.sh"
log "Done. Log out and back in (or restart apps) to pick up the new fonts"
