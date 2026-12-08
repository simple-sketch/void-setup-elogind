#!/bin/sh

# Void Linux (x86_64 glibc, Intel) -> Sway + Noctalia with elogind, PipeWire,
# Bluetooth, and iwd, then stow the matching dotfiles. Run as your normal
# user; sudo is used where needed. Every step is safe to rerun: existing files
# are kept, and on failure you fix the reported problem and run it again.
#
#   ./install-simple.sh          install, then check
#   ./install-simple.sh check    only check (run again after reboot, inside Sway)

set -eu
cd "$(dirname "$0")"

DOTFILES_REPO=https://github.com/simple-sketch/dotfiles-stow
DOTFILES_DIR=$HOME/dotfiles-stow
UNIVERSAL_REPO=https://universalrepo.pages.dev/void
# Published at https://universalrepo.pages.dev/wiki/install/void
UNIVERSAL_FINGERPRINT=0f:fa:c3:8e:fd:cd:c9:52:88:f0:34:ca:df:6c:c6:fa

log() { printf '==> %s\n' "$*"; }
die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}
# Words from list files, without comments.
list() { sed 's/#.*//' "$@" | xargs; }
service_enabled() { [ -e "/var/service/$1" ] || [ -L "/var/service/$1" ]; }
# Installed linuxX.Y kernels as pkgver, e.g. linux7.3-7.3.8_1.
installed_kernels() { xbps-query -l | awk '{print $2}' | sed -n '/^linux[0-9][0-9.]*-[^-]*$/p'; }
# has_ucode PKGVER: its initramfs holds early Intel microcode (file is root-only).
has_ucode() {
  sudo lsinitrd "/boot/initramfs-${1##*-}.img" 2>/dev/null |
    grep -q 'kernel/x86/microcode/GenuineIntel.bin'
}
# Linking a service into /var/service starts it (handbook: Services).
enable_service() {
  for s; do
    [ -d "/etc/sv/$s" ] || die "no such service: /etc/sv/$s"
    service_enabled "$s" || sudo ln -s "/etc/sv/$s" /var/service/
  done
}
# put PATH [MODE]: copy etc/PATH to /etc/PATH unless that already exists.
put() {
  if [ -e "/etc/$1" ]; then
    cmp -s "etc/$1" "/etc/$1" || echo "keeping existing /etc/$1"
  else
    sudo install -Dm "${2:-644}" "etc/$1" "/etc/$1"
  fi
}

preflight() {
  [ "$(id -u)" -ne 0 ] || die "run as your normal user, not root"
  [ "$(xbps-uhelper arch 2>/dev/null)" = x86_64 ] ||
    die "requires Void Linux x86_64 glibc"
  # One daemon per job. acpid handles the same ACPI events as elogind
  # (handbook: Power Management).
  for s in seatd turnstiled acpid rsyslogd syslog-ng metalog isc-ntpd \
    openntpd busybox-ntpd dcron fcron snooze-hourly snooze-daily \
    snooze-weekly snooze-monthly NetworkManager connmand wicd; do
    if service_enabled "$s"; then
      die "$s conflicts with this setup; disable it: sudo rm /var/service/$s"
    fi
  done
  sudo -v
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
  log "Installing packages"
  # shellcheck disable=SC2046 # one word per package
  sudo xbps-install -y $(list packages/*.txt)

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
  ya pkg install
}

extras() {
  if ! command -v zed >/dev/null && [ ! -x "$HOME/.local/bin/zed" ]; then
    log "Installing Zed"
    # Download fully first so a broken transfer never runs half a script.
    zed_installer=$(mktemp)
    curl -fL --retry 3 -o "$zed_installer" https://zed.dev/install.sh
    ZED_CHANNEL=stable sh "$zed_installer"
    rm -f "$zed_installer"
  fi

  log "Installing Flatpak apps from Flathub"
  sudo flatpak remote-add --system --if-not-exists \
    flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  # shellcheck disable=SC2046
  sudo flatpak install --system --assumeyes flathub $(list flatpak.txt)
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

check() {
  failed=0
  ok() { printf '  ok    %s\n' "$1"; }
  bad() {
    printf '  FAIL  %s\n' "$1"
    failed=$((failed + 1))
  }
  expect() {
    desc=$1
    shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else bad "$desc"; fi
  }
  # runsvdir picks up new links within a few seconds.
  running() {
    i=0
    until sudo sv status "$1" 2>/dev/null | grep -q '^run:'; do
      i=$((i + 1))
      [ "$i" -lt 15 ] || return 1
      sleep 1
    done
  }

  log "Checking the system"
  # shellcheck disable=SC2046
  for s in $(list services.txt) iwd; do
    expect "service $s running" running "$s"
  done
  if service_enabled wpa_supplicant; then bad "wpa_supplicant disabled"; else ok "wpa_supplicant disabled"; fi
  kernels=$(installed_kernels)
  [ -n "$kernels" ] || bad "linuxX.Y kernel installed"
  for k in $kernels; do
    expect "Intel microcode in ${k%-*} initramfs" has_ucode "$k"
  done
  for link in /var/service/*; do
    [ -e "$link" ] || bad "broken service link $link"
  done
  for g in socklog video bluetooth wheel; do
    expect "user in group $g" sh -c 'id -nG "$1" | tr " " "\n" | grep -qx "$2"' sh "$(id -un)" "$g"
  done
  for f in xbps.d/10-universalrepository.conf tlp.d/99-default-power-saver.conf \
    alsa/conf.d/50-pipewire.conf alsa/conf.d/99-pipewire-default.conf; do
    expect "/etc/$f" test -e "/etc/$f"
  done
  expect "/etc/cron.weekly/fstrim executable" test -x /etc/cron.weekly/fstrim
  expect "elogind in PAM" grep -Eq '^[[:space:]]*-?session[[:space:]].*pam_elogind[.]so' \
    /etc/pam.d/system-login
  expect "elogind on D-Bus" dbus-send --system --print-reply \
    --dest=org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.DBus.Peer.Ping
  expect ".bash_profile starts Sway" grep -Eq \
    '^[[:space:]]*exec[[:space:]]+dbus-run-session[[:space:]]+sway([[:space:]]|$)' "$HOME/.bash_profile"
  expect "Sway starts the audio helper" grep -Eq \
    '^[[:space:]]*exec[[:space:]].*scripts/audio/start-audio[.]sh' "$HOME/.config/sway/config"
  expect "audio helper executable" test -x "$HOME/.config/sway/scripts/audio/start-audio.sh"

  # These need a logged-in Sway session.
  if [ -n "${WAYLAND_DISPLAY:-}" ]; then
    log "Checking the Sway session"
    expect "elogind session" loginctl session-status
    expect "XDG_RUNTIME_DIR" test -d "${XDG_RUNTIME_DIR:-/nonexistent}"
    expect "PipeWire (wpctl status)" wpctl status
    expect "iwd (iwctl station list)" iwctl station list
    expect "clock synchronized (chrony)" sh -c 'chronyc tracking | grep -q "Leap status *: Normal"'
  else
    echo "  SKIP  session checks: after reboot run ./install-simple.sh check inside Sway"
  fi

  [ "$failed" -eq 0 ]
}

case ${1:-} in
"")
  preflight
  repos
  packages
  configure
  dotfiles
  extras
  wifi
  check || die "installed, but some checks failed (FAIL above); fix them and rerun"
  log "Done. Reboot, log in on tty1 to start Sway, and connect Wi-Fi in Noctalia or with iwctl"
  ;;
check) check || exit 1 ;;
*) die "usage: $0 [check]" ;;
esac
