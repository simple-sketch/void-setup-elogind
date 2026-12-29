#!/bin/sh

# Phase 1 of 2. Void Linux (x86_64 glibc, Intel) -> Sway + Noctalia with
# elogind, PipeWire, Bluetooth, and NetworkManager with the iwd Wi-Fi
# backend, then stow the matching dotfiles.
# Run as your normal user; sudo is used where needed. Every step is safe to
# rerun: replaced files are backed up, and on failure you fix the reported
# problem and run it again.
#
# Ends by running ./check.sh install. Then reboot, connect Wi-Fi, and run
# ./post-install.sh inside Sway for the apps, fonts, Zed, and Flatpak.

set -eu
cd "$(dirname "$0")"
# shellcheck source=lib.sh
. ./lib.sh

UNIVERSAL_REPO=https://universalrepo.pages.dev/void
# Published at https://universalrepo.pages.dev/wiki/install/void
UNIVERSAL_FINGERPRINT=24:31:74:2d:c9:be:6e:67:29:4b:1a:54:8c:54:9a:e7

preflight() {
  require_user
  # One daemon per job. ntpd and crond are Void's generic links to whichever
  # daemon is installed; this setup enables chronyd and cronie by name.
  for s in seatd turnstiled rsyslogd syslog-ng metalog isc-ntpd \
    openntpd busybox-ntpd dcron fcron snooze-hourly snooze-daily \
    snooze-weekly snooze-monthly ntpd crond connmand wicd; do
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
  # xbps takes a package from the first repository that has it, and reads /etc
  # before /usr/share. List Void's own repositories in /etc too, so they win.
  prefer_repo 00-repository-main.conf
  put xbps.d/10-universalrepository.conf

  log "Updating the system and enabling nonfree"
  sudo xbps-install -Syu xbps
  sudo xbps-install -Sy void-repo-nonfree
  prefer_repo 10-repository-nonfree.conf
  sudo xbps-install -Syu
}

# prefer_repo FILE: copy it from /usr/share/xbps.d, but keep a mirror already set.
prefer_repo() {
  [ -e "/etc/xbps.d/$1" ] ||
    sudo install -Dm644 "/usr/share/xbps.d/$1" "/etc/xbps.d/$1"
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
  # network lets the user (and Noctalia) control NetworkManager without a
  # password (Void's polkit rule); wheel lets iwctl talk to iwd; _pipewire gets
  # the realtime limits in /etc/security/limits.d/25-pw-rlimits.conf.
  sudo usermod -aG socklog,video,bluetooth,wheel,network,_pipewire "$(id -un)"
  put tlp.d/99-power-source.conf
  put cron.weekly/fstrim 755
  put firefox/policies/policies.json
  # Route ALSA clients through PipeWire (handbook: PipeWire).
  sudo mkdir -p /etc/alsa/conf.d
  for f in 50-pipewire.conf 99-pipewire-default.conf; do
    [ -e "/etc/alsa/conf.d/$f" ] || # also replaces a dangling link
      sudo ln -sf "/usr/share/alsa/alsa.conf.d/$f" /etc/alsa/conf.d/
  done
  sudo xbps-alternatives -s vim -g vim
  sudo rfkill unblock bluetooth || true
  keyring_pam
  # The Void ISO enables both. acpid handles the same ACPI events as elogind
  # (handbook: Power Management), and there is no firewall in front of sshd; to
  # keep sshd, add it to services.txt.
  for s in acpid sshd; do
    if service_enabled "$s" && ! list services.txt | tr ' ' '\n' | grep -qx "$s"; then
      log "Disabling $s"
      sudo sv down "$s" || true
      sudo rm "/var/service/$s"
    fi
  done
  # shellcheck disable=SC2046
  enable_service $(list services.txt)
}

# Unlock the GNOME keyring with the login password on tty1, and let passwd
# change both passwords together. The leading "-" makes PAM skip the line
# silently if the module is missing.
keyring_pam() {
  keyring_in_pam && return
  add_pam login '-auth optional pam_gnome_keyring.so'
  add_pam login '-session optional pam_gnome_keyring.so auto_start'
  add_pam passwd '-password optional pam_gnome_keyring.so'
}

# add_pam FILE LINE: append LINE to /etc/pam.d/FILE unless it is there.
add_pam() {
  grep -qxF -e "$2" "/etc/pam.d/$1" && return
  if [ ! -e "$BACKUP_DIR/etc/pam.d/$1" ]; then
    mkdir -p "$BACKUP_DIR/etc/pam.d"
    cp -p "/etc/pam.d/$1" "$BACKUP_DIR/etc/pam.d/$1"
    echo "adding pam_gnome_keyring to /etc/pam.d/$1 (backup: $BACKUP_DIR/etc/pam.d/$1)"
  fi
  echo "$2" | sudo tee -a "/etc/pam.d/$1" >/dev/null
}

dotfiles() {
  log "Stowing dotfiles from $DOTFILES_REPO"
  [ -d "$DOTFILES_DIR" ] || git clone "$DOTFILES_REPO" "$DOTFILES_DIR"
  # Real directories keep Stow from linking a whole shared directory into the
  # repository. Its .stowrc (--no-folding) does the same for everything else.
  mkdir -p "$HOME/.config/pipewire/pipewire.conf.d" "$HOME/.config/zed" "$HOME/.local/share" \
    "$HOME/.local/state" "$HOME/.local/bin" "$HOME/.local/share/buku" \
    "$HOME/.local/share/icons/hicolor/scalable/apps" \
    "$HOME/Pictures/Screenshots" "$HOME/Pictures/Wallpapers"
  xdg-user-dirs-update

  # Move /etc/skel defaults out of Stow's way; links from earlier runs stay.
  for f in .bashrc .bash_profile .inputrc .vimrc; do
    if [ -f "$HOME/$f" ] && [ ! -L "$HOME/$f" ]; then
      mkdir -p "$BACKUP_DIR"
      mv "$HOME/$f" "$BACKUP_DIR/"
      echo "backup: $BACKUP_DIR/$f"
    fi
  done
  # Stow changes nothing when any file conflicts. It rejects `--` and ./ names.
  # shellcheck disable=SC2035
  if ! (cd "$DOTFILES_DIR" && stow --target="$HOME" */); then
    # Put the shell startup files back, so the next login still has them.
    for f in .bashrc .bash_profile .inputrc .vimrc; do
      if [ -f "$BACKUP_DIR/$f" ] && [ ! -e "$HOME/$f" ] && [ ! -L "$HOME/$f" ]; then
        mv "$BACKUP_DIR/$f" "$HOME/"
        echo "restored: $HOME/$f"
      fi
    done
    die "Stow failed (see above); move any conflicting files away and rerun"
  fi
}

# Name and email for commits. Values that are already set stay.
git_identity() {
  mkdir -p "${GIT_IDENTITY%/*}"
  git config --file "$GIT_IDENTITY" user.name >/dev/null ||
    git config --file "$GIT_IDENTITY" user.name "$GIT_NAME"
  git config --file "$GIT_IDENTITY" user.email >/dev/null ||
    git config --file "$GIT_IDENTITY" user.email "$GIT_EMAIL"
}

# Last step: stopping wpa_supplicant and dhcpcd drops the network, so the
# packages are installed first and nothing may download after the switch.
# NetworkManager replaces both: it does DHCP itself and drives Wi-Fi through
# iwd (etc/NetworkManager/conf.d/wifi_backend.conf).
network() {
  log "Installing NetworkManager and iwd"
  # shellcheck disable=SC2046 # one word per package
  sudo xbps-install -y $(list packages/network.txt)
  put NetworkManager/conf.d/wifi_backend.conf
  put iwd/main.conf

  log "Switching networking to NetworkManager with iwd"
  warned=
  for link in /var/service/wpa_supplicant /var/service/dhcpcd*; do
    service_enabled "${link#/var/service/}" || continue
    [ -n "$warned" ] ||
      echo "The network disconnects now; reconnect after reboot in Noctalia or with nmtui"
    warned=1
    sudo sv down "$link" || true # free the interfaces before NetworkManager starts
    sudo rm "$link"
  done
  # iwd first: NetworkManager finds it on D-Bus.
  enable_service iwd NetworkManager
}

[ $# -eq 0 ] || die "usage: $0 (phase 2 is ./post-install.sh; to only check, run ./check.sh)"
preflight
repos
packages
configure
dotfiles
git_identity
network
./check.sh install || die "installed, but some checks failed (FAIL above); fix them and rerun"
log "Phase 1 done. Reboot, log in on tty1 to start Sway, connect Wi-Fi in Noctalia or with nmtui, then run ./post-install.sh"
