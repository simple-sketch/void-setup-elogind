# Shared helpers for install.sh, post-install.sh, and check.sh.
# Sourced from the repository root (each script cds there first).
# shellcheck shell=sh disable=SC2034 # variables are used by the sourcing scripts

DOTFILES_REPO=https://github.com/simple-sketch/dotfiles-stow
DOTFILES_DIR=$HOME/dotfiles-stow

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
# missing_packages FILE...: packages from the lists that are not installed.
missing_packages() {
  for p in $(list "$@"); do
    xbps-query "$p" >/dev/null 2>&1 || printf '%s ' "$p"
  done
}

require_user() {
  [ "$(id -u)" -ne 0 ] || die "run as your normal user, not root"
  [ "$(xbps-uhelper arch 2>/dev/null)" = x86_64 ] ||
    die "requires Void Linux x86_64 glibc"
}

# Ask for the password once. Long steps outlast sudo's 5-minute cache, so
# refresh it in the background until the script exits (-n never prompts).
keep_sudo() {
  sudo -v
  while kill -0 "$$" 2>/dev/null && sudo -n -v 2>/dev/null; do sleep 60; done &
  sudo_keepalive=$!
  trap 'kill "$sudo_keepalive" 2>/dev/null' EXIT
}
