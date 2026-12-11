#!/bin/sh

# Phase 2 of 2. Run after install.sh, a reboot, and connecting Wi-Fi
# (NetworkManager with iwd):
# installs the apps and fonts from packages/post-install, yazi plugins, Zed,
# and the Flathub apps. Run as your normal user, ideally in a terminal inside
# Sway. Every step is safe to rerun.
#
# Ends by running ./check.sh, which inside Sway also checks the session.

set -eu
cd "$(dirname "$0")"
# shellcheck source=lib.sh
. ./lib.sh

preflight() {
  require_user
  # Phase 1 must be complete: its packages, the dotfiles, and the network.
  # shellcheck disable=SC2046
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

flatpaks() {
  log "Installing Flatpak apps from Flathub"
  sudo flatpak remote-add --system --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  # shellcheck disable=SC2046
  sudo flatpak install --system --assumeyes flathub $(list flatpak.txt)
}

[ $# -eq 0 ] || die "usage: $0 (to only check the setup, run ./check.sh)"
preflight
packages
yazi_plugins
install_zed
flatpaks
./check.sh || die "installed, but some checks failed (FAIL above); fix them and rerun"
log "Done. Log out and back in (or restart apps) to pick up the new fonts"
