#!/bin/sh

# Check the setup; changes nothing and is safe to rerun. Exits 1 if any
# check fails.
#   ./check.sh install  phase 1 only (install.sh runs this at the end)
#   ./check.sh          phase 1 and phase 2 (post-install.sh runs this)
# Inside Sway it also checks the session (PipeWire, iwd, chrony).

set -eu
cd "$(dirname "$0")"
# shellcheck source=lib.sh
. ./lib.sh

case ${1:-all} in
install | all) mode=${1:-all} ;;
*) die "usage: $0 [install|all]" ;;
esac

failed=0
ok() { printf '  ok    %s\n' "$1"; }
bad() {
  printf '  FAIL  %s\n' "$1"
  failed=$((failed + 1))
}
# expect DESCRIPTION COMMAND...: ok when the command succeeds.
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
# expect_packages FILE...: every package from the lists is installed.
expect_packages() {
  missing=$(missing_packages "$@")
  if [ -z "$missing" ]; then ok "packages from $*"; else bad "packages from $* (missing: ${missing% })"; fi
}

require_user
sudo -v # ask for the password once, before the output starts

log "Checking the system (install.sh)"
expect_packages packages/install/*.txt
# shellcheck disable=SC2046 # one word per service
for s in $(list services.txt) iwd; do
  expect "service $s running" running "$s"
done
if service_enabled wpa_supplicant; then bad "wpa_supplicant disabled"; else ok "wpa_supplicant disabled"; fi
for link in /var/service/*; do
  [ -e "$link" ] || bad "broken service link $link"
done
kernels=$(installed_kernels)
[ -n "$kernels" ] || bad "linuxX.Y kernel installed"
for k in $kernels; do
  expect "Intel microcode in ${k%-*} initramfs" has_ucode "$k"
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

if [ "$mode" = all ]; then
  log "Checking apps and fonts (post-install.sh)"
  expect_packages packages/post-install/*.txt
  # mpv.conf loads uosc and its fonts from these package paths.
  expect "mpv loads uosc" grep -qx 'script=/usr/share/mpv/scripts/uosc' "$HOME/.config/mpv/mpv.conf"
  expect "mpv thumbfast script" test -f "$HOME/.config/mpv/scripts/thumbfast.lua"
  for f in scripts/uosc/main.lua fonts/uosc_icons.otf fonts/uosc_textures.ttf; do
    expect "/usr/share/mpv/$f" test -f "/usr/share/mpv/$f"
  done
  expect "Nerd Fonts in fontconfig" sh -c 'fc-list : family | grep -q "Nerd Font"'
  expect "Zed installed" sh -c 'command -v zed || test -x "$HOME/.local/bin/zed"'
  expect "Flathub remote" sh -c 'flatpak remotes --system --columns=name | grep -qx flathub'
  # shellcheck disable=SC2046 # one word per app
  for app in $(list flatpak.txt); do
    expect "Flatpak $app" flatpak info --system "$app"
  done
else
  echo "  SKIP  apps and fonts: run ./post-install.sh after reboot"
fi

# These need a logged-in Sway session.
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  log "Checking the Sway session"
  expect "elogind session" loginctl session-status
  expect "XDG_RUNTIME_DIR" test -d "${XDG_RUNTIME_DIR:-/nonexistent}"
  expect "PipeWire (wpctl status)" wpctl status
  expect "iwd (iwctl station list)" iwctl station list
  expect "clock synchronized (chrony)" sh -c 'chronyc tracking | grep -q "Leap status *: Normal"'
else
  echo "  SKIP  session checks: run ./check.sh in a terminal inside Sway"
fi

if [ "$failed" -ne 0 ]; then
  log "$failed check(s) failed"
  exit 1
fi
log "All checks passed"
