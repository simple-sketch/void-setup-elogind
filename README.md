# Void Linux · Sway + Noctalia

Sets up an Intel desktop with Sway, Noctalia, elogind, PipeWire, Bluetooth,
iwd, chrony time sync, cronie, TLP, and a weekly SSD TRIM job. Clones
[dotfiles-stow](https://github.com/simple-sketch/dotfiles-stow) to
`~/dotfiles-stow` and links it with GNU Stow.

## Install

Requires **Void Linux x86_64 glibc**, an Intel GPU, working networking, and a
normal user with `sudo`. Run as that user, not with `sudo`:

```sh
./install.sh
sudo reboot
```

It asks for your password once, at the start, and keeps sudo unlocked until it
exits, so the rest can run unattended. On the first run it also asks to import
the UniversalRepository key: answer `Y` only if the fingerprint shown matches
`UNIVERSAL_FINGERPRINT` in `install.sh`.

Log in on **tty1** to start Sway, connect to Wi-Fi from Noctalia's Wi-Fi panel
(or `iwctl`), then check the whole setup from a terminal inside Sway:

```sh
./check.sh
```

The installer stops if a conflicting service is enabled (seatd, turnstiled,
acpid, or another syslog, NTP, cron, or network daemon). Disable it with
`sudo rm /var/service/<name>` and rerun.

## What is where

| Path               | Contents                                                |
| ------------------ | ------------------------------------------------------- |
| `install.sh`       | The installer; runs `check.sh` at the end               |
| `check.sh`         | Read-only check of the finished setup                   |
| `packages/*.txt`   | XBPS packages, installed in one transaction             |
| `flatpak.txt`      | Flathub apps, installed system-wide                     |
| `services.txt`     | runit services to enable (iwd is enabled last)          |
| `etc/`             | Files copied to `/etc` when missing                     |
| `install_fonts.sh` | Optional Noto and Nerd Fonts (large download)           |
| `install-old.sh`   | Previous installer, kept until `install.sh` is verified |

Add or remove a package by editing a list; `#` starts a comment.

## Checks

`check.sh` changes nothing and prints `ok` or `FAIL` for each item: services,
Intel microcode in the initramfs, groups, `/etc` files, PAM, D-Bus, the Sway
startup, and mpv's uosc and thumbfast. Inside Sway it also checks the session, PipeWire, iwd, and
chrony; elsewhere it prints `SKIP` for those. It exits 1 if anything failed:
fix that item and run it again. Right after boot, chrony may need a minute to
sync the clock.

## Reruns and failures

Every step is safe to rerun. Existing `/etc` files and the dotfiles checkout
are kept as they are. Default `.bashrc`, `.bash_profile`, `.inputrc`, and
`.vimrc` files are moved to `~/.dotfiles-backup/<date>/` before stowing. Stow
changes nothing when another file conflicts; move that file away and rerun.

There is no automatic rollback: fix the reported problem and run the
installer again.

## Wi-Fi

iwd replaces wpa_supplicant as the installer's **last** step, so the Wi-Fi
connection drops only after all downloads. dhcpcd keeps assigning addresses.
After reboot, pick the network in Noctalia (or run `iwctl`) and enter the
password once; iwd remembers it.

## Sound and Bluetooth

The login profile launches `dbus-run-session sway`. Sway's config starts
`~/.config/sway/scripts/audio/start-audio.sh`, which runs PipeWire for the
session. The `pipewire` Stow package owns the WirePlumber and pipewire-pulse
drop-ins. Do not run a separate PulseAudio server.

Use Noctalia's panels to pair Bluetooth devices and pick audio outputs.

Sway logs: `~/.local/state/sway.log`. System logs: `svlogtail`.

## Video

`mpv` is the video player, with the `uosc` UI from the Void repositories and
[thumbfast](https://github.com/po5/thumbfast) seekbar thumbnails. The `mpv` Stow
package's `mpv.conf` loads uosc and its fonts straight from `/usr/share/mpv`;
`thumbfast.lua` is kept in that package because Void does not package it. The
dotfiles make mpv the default video and audio app and put it on workspace 5.

yt-dlp and mpv-mpris are not installed: mpv plays local files and direct
media URLs, and the media keys and Noctalia's media controls (MPRIS) do not
reach it.

## Optional

```sh
./install_fonts.sh  # Noto and Nerd Fonts (large download)
```

## Old installer

`install-old.sh` is the previous 905-line installer, unchanged. It keeps its
package lists inside the script, has rollback, and leaves wpa_supplicant
running unless started with `IWD_SWITCH=force`. It is kept only as a
fallback: once `install.sh` and `./check.sh` pass on a fresh install, delete it:

```sh
git rm install-old.sh
```
