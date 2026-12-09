#!/bin/sh

# Phase 1 of 2. Void Linux (x86_64 glibc, Intel) -> Sway + Noctalia with
# elogind, PipeWire, Bluetooth, and iwd, then stow the matching dotfiles.
# Run as your normal user; sudo is used where needed. Every step is safe to
# rerun: existing files are kept, and on failure you fix the reported problem
# and run it again.
#
# Ends by running ./check.sh install. Then reboot, connect Wi-Fi, and run
# ./post-install.sh inside Sway for the apps, fonts, Zed, and Flatpak.

set -eu
cd "$(dirname "$0")"
# shellcheck source=lib.sh
. ./lib.sh

UNIVERSAL_REPO=https://universalrepo.pages.dev/void
# Published at https://universalrepo.pages.dev/wiki/install/void
UNIVERSAL_FINGERPRINT=0f:fa:c3:8e:fd:cd:c9:52:88:f0:34:ca:df:6c:c6:fa

preflight() {
  require_user
  # One daemon per job. acpid handles the same ACPI events as elogind
  # (handbook: Power Management).
  for s in seatd turnstiled acpid rsyslogd syslog-ng metalog isc-ntpd \
    openntpd busybox-ntpd dcron fcron snooze-hourly snooze-daily \
    snooze-weekly snooze-monthly NetworkManager connmand wicd; do
    if service_enabled "$s"; then
      die "$s conflicts with this setup; disable it: sudo rm /var/service/$s"
    fi
  done
  keep_sudo
}

repos() {
  log "Verifying UniversalRepository (expected key $UNIVERSAL_FINGERPRINT)"
  # -i ignores configured repositories: trust only this URL until its key matches.
  sudo xbps-install -S -i --repository="$UNIVERSAL_REPO"
  xbps-query -i --repository="$UNIVERSAL_REPO" -vL |
    grep -qiF "$UNIVERSAL_FINGERPRINT" ||
    die "UniversalRepository key does not match $UNIVERSAL_FINGERPRINT"
  put xbps.d/10-universalrepository.conf
  # The key was verified for this URL only; refuse a different one.
  cmp -s etc/xbps.d/10-universalrepository.conf /etc/xbps.d/10-universalrepository.conf ||
    die "/etc/xbps.d/10-universalrepository.conf points elsewhere; remove it and rerun"

  log "Updating the system and enabling nonfree and multilib"
  sudo xbps-install -Syu xbps
  sudo xbps-install -Sy void-repo-nonfree void-repo-multilib void-repo-multilib-nonfree
  sudo xbps-install -Syu
}

packages() {
  log "Installing base packages"
  # shellcheck disable=SC2046 # one word per package
  sudo xbps-install -y $(list packages/install/*.txt)

  # intel-ucode needs an initramfs rebuild (handbook: Firmware). Checking each
  # image instead of the package also retries a rebuild that failed earlier.
  for k in $(installed_kernels); do
    has_ucode "$k" && continue
    log "Adding Intel microcode to the ${k%-*} initramfs"
    # Reconfiguring linuxX.Y runs its kernel hooks, including dracut.
    sudo xbps-reconfigure -f "${k%-*}" ||
      die "initramfs rebuild for ${k%-*} failed; fix it and rerun"
  done
}

configure() {
  log "Configuring the system"
  # wheel lets the user (and Noctalia) control iwd.
  sudo usermod -aG socklog,video,bluetooth,wheel "$(id -un)"
  put tlp.d/99-default-power-saver.conf
  put cron.weekly/fstrim 755
  # Route ALSA clients through PipeWire (handbook: PipeWire).
  sudo mkdir -p /etc/alsa/conf.d
  for f in 50-pipewire.conf 99-pipewire-default.conf; do
    [ -e "/etc/alsa/conf.d/$f" ] || # also replaces a dangling link
      sudo ln -sf "/usr/share/alsa/alsa.conf.d/$f" /etc/alsa/conf.d/
  done
  sudo xbps-alternatives -s vim -g vim
  sudo rfkill unblock bluetooth || true
  # shellcheck disable=SC2046
  enable_service $(list services.txt)
}

dotfiles() {
  log "Stowing dotfiles from $DOTFILES_REPO"
  [ -d "$DOTFILES_DIR" ] || git clone "$DOTFILES_REPO" "$DOTFILES_DIR"
  # Real directories keep Stow from folding shared parents into one package.
  mkdir -p "$HOME/.config/pipewire/pipewire.conf.d" "$HOME/.local/share" \
    "$HOME/.local/state" "$HOME/.local/bin" \
    "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers"
  xdg-user-dirs-update

  # Move /etc/skel defaults out of Stow's way; links from earlier runs stay.
  backup=$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)
  for f in .bashrc .bash_profile .inputrc .vimrc; do
    if [ -f "$HOME/$f" ] && [ ! -L "$HOME/$f" ]; then
      mkdir -p "$backup"
      mv "$HOME/$f" "$backup/"
      echo "backup: $backup/$f"
    fi
  done
  # Stow changes nothing when any file conflicts. It rejects `--` and ./ names.
  # shellcheck disable=SC2035
  (cd "$DOTFILES_DIR" && stow --target="$HOME" */) ||
    die "Stow found conflicting files (listed above); move them away and rerun"
}

# Last step: stopping wpa_supplicant drops Wi-Fi, so nothing may download after it.
wifi() {
  log "Switching Wi-Fi to iwd"
  if service_enabled wpa_supplicant; then
    echo "Wi-Fi disconnects now; reconnect after reboot in Noctalia or with iwctl"
    sudo sv down wpa_supplicant || true # free the interface before iwd starts
    sudo rm /var/service/wpa_supplicant
  fi
  enable_service iwd
}

[ $# -eq 0 ] || die "usage: $0 (phase 2 is ./post-install.sh; to only check, run ./check.sh)"
preflight
repos
packages
configure
dotfiles
wifi
./check.sh install || die "installed, but some checks failed (FAIL above); fix them and rerun"
log "Phase 1 done. Reboot, log in on tty1 to start Sway, connect Wi-Fi in Noctalia or with iwctl, then run ./post-install.sh"
