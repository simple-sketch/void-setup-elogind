# Shared helpers for install.sh, post-install.sh, and check.sh.
# Sourced from the repository root (each script cds there first).
# shellcheck shell=sh disable=SC2034 # variables are used by the sourcing scripts

DOTFILES_REPO=https://github.com/simple-sketch/dotfiles-stow
DOTFILES_DIR=$HOME/dotfiles-stow
# The dotfiles' .gitconfig includes this file. The address is GitHub's public
# no-reply one; if you are not simple-sketch, change both values.
GIT_IDENTITY=$HOME/.config/git/identity
GIT_NAME=simple-sketch
GIT_EMAIL=228349102+simple-sketch@users.noreply.github.com
# Files the scripts replace are moved or copied here first.
BACKUP_DIR=$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)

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
# The lines that install.sh adds for the GNOME keyring are there.
keyring_in_pam() {
  grep -Eq '^-?auth[[:space:]].*pam_gnome_keyring[.]so' /etc/pam.d/login &&
    grep -Eq '^-?session[[:space:]].*pam_gnome_keyring[.]so' /etc/pam.d/login &&
    grep -Eq '^-?password[[:space:]].*pam_gnome_keyring[.]so' /etc/pam.d/passwd
}
# Linking a service into /var/service starts it (handbook: Services).
enable_service() {
  for s; do
    [ -d "/etc/sv/$s" ] || die "no such service: /etc/sv/$s"
    service_enabled "$s" || sudo ln -s "/etc/sv/$s" /var/service/
  done
}
# put PATH [MODE]: install etc/PATH as /etc/PATH. The repository owns these files:
# a differing one is backed up, then overwritten, and check.sh compares them.
put() {
  if [ -e "/etc/$1" ] && ! cmp -s "etc/$1" "/etc/$1"; then
    mkdir -p "$BACKUP_DIR/etc/${1%/*}"
    sudo cp -p "/etc/$1" "$BACKUP_DIR/etc/$1"
    echo "replacing /etc/$1 (backup: $BACKUP_DIR/etc/$1)"
  fi
  sudo install -Dm "${2:-644}" "etc/$1" "/etc/$1"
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
  (
    # The trap runs only after a refresh in progress ends, so drop_sudo can wait.
    trap 'exit 0' TERM
    while kill -0 "$$" 2>/dev/null && sudo -n -v 2>/dev/null; do
      sleep 60 &
      wait "$!"
    done
  ) &
  sudo_keepalive=$!
  trap 'kill "$sudo_keepalive" 2>/dev/null || true' EXIT
}
# Stop refreshing and forget the password, before running an unpinned installer.
drop_sudo() {
  kill "$sudo_keepalive" 2>/dev/null || true
  wait "$sudo_keepalive" 2>/dev/null || true
  trap - EXIT
  sudo -k
}
