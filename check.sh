#!/bin/sh

# Check the setup; changes nothing and is safe to rerun. Exits 1 if any
# check fails.
#   ./check.sh install  phase 1 only (install.sh runs this at the end)
#   ./check.sh          phase 1 and phase 2 (post-install.sh runs this)
# Inside Sway it also checks the session (elogind, PipeWire,
# NetworkManager, iwd, chrony).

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

# extra KIND KNOWN: report names from stdin that are not among the KNOWN words.
# A reinstall would not bring these back, but they are not failures.
extra() {
  while read -r name; do
    case " $2 " in
    *" $name "*) ;;
    *) printf '  extra %s %s\n' "$1" "$name" ;;
    esac
  done
}

require_user
# Ask for the password once, before the output starts.
sudo -v || die "no sudo password, so nothing was checked; run ./check.sh"

log "Checking the system (install.sh)"
expect_packages packages/install/*.txt packages/network.txt
# shellcheck disable=SC2046 # one word per service
for s in $(list services.txt) iwd NetworkManager; do
  expect "service $s running" running "$s"
done
# NetworkManager replaces the first two, elogind the third.
for s in wpa_supplicant dhcpcd acpid; do
  if ls -d /var/service/"$s"* >/dev/null 2>&1; then bad "$s disabled"; else ok "$s disabled"; fi
done
for link in /var/service/*; do
  [ -e "$link" ] || bad "broken service link $link"
done
kernels=$(installed_kernels)
[ -n "$kernels" ] || bad "linuxX.Y kernel installed"
for k in $kernels; do
  expect "Intel microcode in ${k%-*} initramfs" has_ucode "$k"
done
for g in socklog video bluetooth wheel network _pipewire; do
  expect "user in group $g" sh -c 'id -nG "$1" | tr " " "\n" | grep -qx "$2"' sh "$(id -un)" "$g"
done
for f in xbps.d/10-universalrepository.conf tlp.d/99-power-source.conf \
  NetworkManager/conf.d/wifi_backend.conf iwd/main.conf cron.weekly/fstrim \
  firefox/policies/policies.json; do
  expect "/etc/$f matches etc/$f" cmp "etc/$f" "/etc/$f"
done
for f in alsa/conf.d/50-pipewire.conf alsa/conf.d/99-pipewire-default.conf; do
  expect "/etc/$f" test -e "/etc/$f"
done
# xbps takes a package from the first repository that has it.
expect "Void repositories come before UniversalRepository" sh -c \
  'xbps-query -L | awk "/universalrepo/ {u = 1} u && /\/current(\/nonfree)? / {late = 1} END {exit late}"'
expect "NetworkManager uses iwd for Wi-Fi" sh -c \
  'NetworkManager --print-config | grep -Eqx "wifi[.]backend=iwd"'
# Firefox ignores the whole file when it is not valid JSON.
expect "Firefox policies are valid JSON" jq -e .policies /etc/firefox/policies/policies.json
expect "/etc/cron.weekly/fstrim executable" test -x /etc/cron.weekly/fstrim
expect "elogind in PAM" grep -Eq '^[[:space:]]*-?session[[:space:]].*pam_elogind[.]so' \
  /etc/pam.d/system-login
expect "elogind on D-Bus" dbus-send --system --print-reply \
  --dest=org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.DBus.Peer.Ping
expect "GNOME keyring in PAM" keyring_in_pam
for k in user.name user.email; do
  expect "git $k in $GIT_IDENTITY" git config --file "$GIT_IDENTITY" "$k"
done
# The dotfiles know their own files; their script prints the same ok/FAIL lines.
dotfiles_check=$DOTFILES_DIR/check-setup.sh
if [ -x "$dotfiles_check" ]; then
  "$dotfiles_check" "$mode" || bad "dotfiles (see above)"
else
  bad "$dotfiles_check exists (update the dotfiles: git pull)"
fi

if [ "$mode" = all ]; then
  log "Checking apps and fonts (post-install.sh)"
  expect_packages packages/post-install/*.txt
  # foot, Neovide, and Zed name JetBrainsMono families; Symbols is the icon fallback.
  for f in "JetBrainsMono Nerd Font" "JetBrainsMono Nerd Font Mono" "Symbols Nerd Font"; do
    expect "font $f" fc-list -q "$f"
  done
  expect "Zed installed" sh -c 'command -v zed || test -x "$HOME/.local/bin/zed"'
  expect "sway-overview starts" "$HOME/.local/bin/sway-overview" --help
  expect "Flathub remote" sh -c 'flatpak remotes --system --columns=name | grep -qx flathub'
  # shellcheck disable=SC2046 # one word per app
  for app in $(list flatpak.txt); do
    expect "Flatpak $app" flatpak info --system "$app"
  done

  log "Looking for extras: add them to a list or ignore.txt, or remove them"
  xbps-query -m | while read -r p; do xbps-uhelper getpkgname "$p"; done |
    extra package "$(list packages/install/*.txt packages/network.txt packages/post-install/*.txt ignore.txt)"
  for link in /var/service/*; do echo "${link##*/}"; done | grep -v '^agetty-' |
    extra service "$(list services.txt ignore.txt) iwd NetworkManager"
  flatpak list --system --app --columns=application | extra Flatpak "$(list flatpak.txt)"
else
  echo "  SKIP  apps and fonts: run ./post-install.sh after reboot"
fi

# These need a logged-in Sway session.
if [ -n "${WAYLAND_DISPLAY:-}" ]; then
  log "Checking the Sway session"
  expect "elogind session" loginctl session-status
  expect "XDG_RUNTIME_DIR" test -d "${XDG_RUNTIME_DIR:-/nonexistent}"
  expect "PipeWire (wpctl status)" wpctl status
  expect "NetworkManager (nmcli general)" nmcli general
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
