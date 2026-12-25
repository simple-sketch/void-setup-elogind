# Void Linux · Sway + Noctalia

Sets up an Intel desktop with Sway, Noctalia, elogind, PipeWire, Bluetooth,
NetworkManager with the iwd Wi-Fi backend, chrony time sync, cronie, TLP, and
a weekly SSD TRIM job. Clones [dotfiles-stow](https://github.com/simple-sketch/dotfiles-stow) to
`~/dotfiles-stow` and links it with GNU Stow.

## Install

Requires **Void Linux x86_64 glibc**, an Intel GPU, working networking, and a
normal user with `sudo`. Run as that user, not with `sudo`. Installation has
two phases with a reboot in between:

```sh
./install.sh       # phase 1: base system, Sway + Noctalia, dotfiles, NetworkManager + iwd
sudo reboot
# log in on tty1 (starts Sway), connect Wi-Fi in Noctalia or with nmtui
./post-install.sh  # phase 2: apps, fonts, yazi plugins, Zed, Flatpak apps
```

**Phase 1** (`install.sh`) installs `packages/install/*.txt` and sets up
everything needed to boot into a working desktop: services, Intel microcode,
PipeWire, Bluetooth, the dotfiles, and NetworkManager with iwd. It ends with
`./check.sh install`.

**Phase 2** (`post-install.sh`) updates the system, then installs
`packages/post-install/*.txt` (apps and fonts, including Nerd Fonts), yazi
plugins (`ya pkg install`), Zed, and the Flathub apps. It refuses to start
until phase 1 is complete, and ends with the full `./check.sh`. Run it from a
terminal inside Sway so the session checks run too.

Each script asks for your password once, at the start, and keeps sudo unlocked
until it exits, so the rest can run unattended. On the first run `install.sh`
also asks to import the UniversalRepository key: answer `Y` only if the
fingerprint shown matches `UNIVERSAL_FINGERPRINT` in `install.sh`.

The installer stops if a conflicting service is enabled (seatd, turnstiled,
acpid, or another syslog, NTP, or cron daemon, connmand, or wicd). Disable it with
`sudo rm /var/service/<name>` and rerun.

## What is where

| Path                          | Contents                                          |
| ----------------------------- | ------------------------------------------------- |
| `install.sh`                  | Phase 1; runs `check.sh install` at the end       |
| `post-install.sh`             | Phase 2, after reboot; runs `check.sh` at the end |
| `check.sh`                    | Read-only check: `install` (phase 1) or all       |
| `lib.sh`                      | Helpers shared by the three scripts               |
| `packages/install/*.txt`      | Phase 1 XBPS packages (base system, desktop)      |
| `packages/network.txt`        | iwd and NetworkManager, installed last in phase 1 |
| `packages/post-install/*.txt` | Phase 2 XBPS packages (apps, fonts)               |
| `flatpak.txt`                 | Flathub apps, installed system-wide in phase 2    |
| `services.txt`                | runit services to enable (not iwd/NetworkManager) |
| `etc/`                        | Files copied to `/etc` when missing               |

Add or remove a package by editing a list; `#` starts a comment. Put it in
`packages/install` only if the desktop needs it on first boot (the Sway
config's terminal and browser, or a tool `install.sh` itself uses); everything
else goes in `packages/post-install`.

## Checks

`check.sh` changes nothing and prints `ok` or `FAIL` for each item. Phase 1
checks: installed packages, services, Intel microcode in the initramfs, groups,
`/etc` files, the NetworkManager Wi-Fi backend, PAM, D-Bus, and the Sway startup. Phase 2 checks (skipped by
`./check.sh install`): installed apps and fonts, mpv's uosc and thumbfast, the
buku database and fzbuku, Nerd
Fonts in fontconfig, Zed, and the Flatpak apps. Inside Sway it also checks the
session, PipeWire, NetworkManager, iwd, and chrony; elsewhere it prints `SKIP` for those. It exits 1 if anything failed:
fix that item and run it again. Right after boot, chrony may need a minute to
sync the clock.

## Reruns and failures

Every step of both scripts is safe to rerun. Existing `/etc` files and the dotfiles checkout
are kept as they are. Default `.bashrc`, `.bash_profile`, `.inputrc`, and
`.vimrc` files are moved to `~/.dotfiles-backup/<date>/` before stowing. Stow
changes nothing when another file conflicts; move that file away and rerun.

There is no automatic rollback: fix the reported problem and run the same
script again.

## Wi-Fi

NetworkManager manages the network, with iwd as its Wi-Fi backend
(`etc/NetworkManager/conf.d/wifi_backend.conf`). NetworkManager also does DHCP,
so iwd's own network configuration stays off (`etc/iwd/main.conf`).

The **last** step of `install.sh` installs `packages/network.txt`, then
removes the installer's wpa_supplicant and dhcpcd services and enables iwd and
NetworkManager. The connection drops only after all phase 1 downloads; phase 2
downloads run after the reboot, over NetworkManager. Wired Ethernet reconnects
by itself. For Wi-Fi, pick the network in Noctalia (or run `nmtui`) and enter
the password once; NetworkManager remembers it.

The `network` group lets you (and Noctalia) change connections without a
password. Use `nmcli` or `nmtui`, not `iwctl`, to connect: networks saved by
iwctl alone are unknown to NetworkManager.

## Sound and Bluetooth

The login profile launches `dbus-run-session sway`. Sway's config starts
`~/.config/sway/scripts/audio/start-audio.sh`, which runs PipeWire for the
session. The `pipewire` Stow package owns the WirePlumber and pipewire-pulse
drop-ins. Do not run a separate PulseAudio server.

Use Noctalia's panels to pair Bluetooth devices and pick audio outputs.

Sway logs: `~/.local/state/sway.log`. System logs: `svlogtail`.

## Power

TLP uses its performance profile on AC and power-saver on battery
(`etc/tlp.d/99-power-source.conf`). CPU turbo boost is on in the performance
and balanced profiles and off in power-saver. It must also be enabled in the
BIOS (Dell: Performance > Intel TurboBoost); if `grep -w ida /proc/cpuinfo`
prints nothing, the firmware has it disabled.

## Video

`mpv` is the video player, with the `uosc` UI from the Void repositories and
[thumbfast](https://github.com/po5/thumbfast) seekbar thumbnails. The `mpv` Stow
package's `mpv.conf` loads uosc and its fonts straight from `/usr/share/mpv`;
`thumbfast.lua` is kept in that package because Void does not package it. The
dotfiles make mpv the default video and audio app and put it on workspace 5.

`yt-dlp` lets mpv play YouTube and other site URLs, capped at 1080p without
AV1 (`ytdl-format` in `mpv.conf`). Newsboat opens YouTube links in mpv through
the `newsboat` Stow package's `newsboat-open`.

mpv-mpris is not installed: the media keys and Noctalia's media controls
(MPRIS) do not reach mpv.

## Bookmarks

Bookmarks live in [buku](https://github.com/jarun/buku). The dotfiles `buku`
package holds the bookmark database (`~/.local/share/buku/bookmarks.db`, a
link into `~/dotfiles-stow`), so a fresh install starts with the same
bookmarks; commit the database there after changing bookmarks. `install.sh`
creates `~/.local/share/buku` first so Stow links only the database file.

`fzbuku` (also in the launcher) browses bookmarks by category with fzf:
videos open in mpv, everything else in Firefox, and `w3m` previews pages. Sway
floats its window.
