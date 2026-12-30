# Void Linux · Sway + Noctalia

Sets up an Intel desktop with Sway, Noctalia, elogind, PipeWire, Bluetooth,
NetworkManager with the iwd Wi-Fi backend, chrony time sync, cronie, TLP, and
a weekly SSD TRIM job. Clones [dotfiles-stow](https://github.com/simple-sketch/dotfiles-stow) to
`~/dotfiles-stow` and links it with GNU Stow.

## Install

Requires **Void Linux x86_64 glibc**, an Intel CPU and GPU, working networking,
and a normal user with `sudo`. Run as that user, not with `sudo`. A fresh Void
system has no Git, so update it and install that first:

```sh
sudo xbps-install -Syu xbps && sudo xbps-install -Syu
sudo xbps-install git
git clone https://github.com/simple-sketch/void-setup-elogind.git
cd void-setup-elogind
```

Installation has two phases with a reboot in between:

```sh
./install.sh       # phase 1: base system, Sway + Noctalia, dotfiles, NetworkManager + iwd
sudo reboot
# log in on tty1 (starts Sway), connect Wi-Fi in Noctalia or with nmtui
./post-install.sh  # phase 2: apps, fonts, Flatpak apps, yazi plugins, Zed, sway-overview
```

**Phase 1** (`install.sh`) installs `packages/install/*.txt` and sets up
everything needed to boot into a working desktop: services, Intel microcode,
PipeWire, Bluetooth, the dotfiles, and NetworkManager with iwd. It ends with
`./check.sh install`.

**Phase 2** (`post-install.sh`) updates the system, then installs
`packages/post-install/*.txt` (apps and fonts), the Flathub apps,
JetBrainsMono Nerd Font (a pinned download from its GitHub release), yazi
plugins (`ya pkg install`), Zed, and
[sway-overview](https://github.com/simple-sketch/sway-overview) (built from a
pinned commit). It refuses to start until phase 1 is complete, and ends with the
full `./check.sh`. Run it from a terminal inside Sway so the session checks run
too.

Each script asks for your password at the start and keeps sudo unlocked, so the
installation can run unattended. `post-install.sh` locks sudo again before
running Zed's unpinned installer, so it asks a second time for the final checks;
if that prompt times out, run `./check.sh`. On the first run `install.sh` also
asks to import the UniversalRepository key: answer `Y` only if the fingerprint
shown matches `UNIVERSAL_FINGERPRINT` in `install.sh`.

The installer stops if a conflicting service is enabled (seatd, turnstiled,
connmand, wicd, or another syslog, NTP, or cron daemon). Disable it with
`sudo rm /var/service/<name>` and rerun. It disables two services that the Void
ISO enables: acpid, which overlaps with elogind, and sshd, because this setup has
no firewall. To keep sshd, add it to `services.txt`.

### After phase 2

These steps are personal, so the scripts leave them to you:

```sh
gh auth login    # GitHub access for git push
git -C ~/dotfiles-stow config core.hooksPath .githooks   # check before each commit
```

`install.sh` writes the Git name and email from `lib.sh` to
`~/.config/git/identity`, keeping values that are already set. If you are not
simple-sketch, change `GIT_NAME` and `GIT_EMAIL` in `lib.sh` first.

The first Neovim start can change LazyVim's plugin versions. To go back to the
ones in the dotfiles:

```sh
git -C ~/dotfiles-stow checkout -- lazyvim/.config/nvim/lazy-lock.json
nvim --headless "+Lazy! restore" +qa
```

## What is where

| Path                          | Contents                                          |
| ----------------------------- | ------------------------------------------------- |
| `install.sh`                  | Phase 1; runs `check.sh install` at the end       |
| `post-install.sh`             | Phase 2, after reboot; runs `check.sh` at the end |
| `check.sh`                    | Read-only check: `install` (phase 1) or all       |
| `lib.sh`                      | Helpers shared by the scripts                     |
| `packages/install/*.txt`      | Phase 1 XBPS packages (base system, desktop)      |
| `packages/network.txt`        | iwd and NetworkManager; last in phase 1           |
| `packages/post-install/*.txt` | Phase 2 XBPS packages (apps, fonts)               |
| `flatpak.txt`                 | Flathub apps, installed system-wide in phase 2    |
| `services.txt`                | runit services to enable, except network ones     |
| `ignore.txt`                  | Names `check.sh` does not report as extra         |
| `etc/`                        | Files installed to `/etc`, replacing existing     |

Add or remove a package by editing a list; `#` starts a comment. Put it in
`packages/install` only if the desktop needs it on first boot (the Sway
config's terminal and browser, or a tool `install.sh` itself uses); everything
else goes in `packages/post-install`.

## Checks

`check.sh` changes nothing and prints `ok` or `FAIL` for each item. Phase 1
checks: installed packages, services, Intel microcode in the initramfs, groups,
`/etc` files, the repository order, the NetworkManager Wi-Fi backend, PAM, and
D-Bus. Phase 2 checks (skipped by `./check.sh install`): installed apps and
fonts, the JetBrainsMono and symbols Nerd Fonts, Zed, sway-overview, and the Flatpak
apps. The linked dotfiles are checked by `check-setup.sh` in the dotfiles repository.
Inside Sway it also checks the session, the running audio services, PipeWire,
NetworkManager, iwd, and chrony; elsewhere it prints `SKIP` for those. It exits
1 if anything failed: fix that item and run it again. It also prints
`extra` for packages, services, and Flatpak apps that are installed but in no
list, so a reinstall would not bring them back. Extras never fail the check: add
each to a list or to `ignore.txt`, or remove it. Right after boot, chrony
may need a minute to sync the clock.

## Reruns and failures

Every step of both scripts is safe to rerun. The dotfiles checkout is kept as it
is. The files in `etc/` overwrite those in `/etc`, so make changes here, rerun,
and reboot. A differing file is first copied to
`~/.dotfiles-backup/<date>/etc/`.

Default `.bashrc`, `.bash_profile`, `.inputrc`, and `.vimrc` files are moved to
`~/.dotfiles-backup/<date>/` before stowing. Stow changes nothing when another
file conflicts, and the moved files are put back; move the conflicting file away
and rerun.

There is no automatic rollback: fix the reported problem and run the same
script again.

## Repositories

`noctalia`, `luciole`, and `bibata-cursor-theme` come from
[UniversalRepository](https://universalrepo.pages.dev/), a third-party
repository. xbps takes a package from the first repository that has it, so
`install.sh` copies Void's main and nonfree repository files to `/etc/xbps.d`,
where they are read before it. A mirror you already chose there is kept.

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

## Session, sound, and Bluetooth

The dotfiles start Sway from the login profile and supervise the audio daemons
with runit; see their
[README](https://github.com/simple-sketch/dotfiles-stow#audio). Do not run a
separate PulseAudio server, and do not add the PipeWire autostart links from the
Void Handbook, which would start the daemons twice.

`install.sh` adds `pam_gnome_keyring` to `/etc/pam.d/login`, so logging in on tty1
unlocks the keyring. This needs a keyring with the same password as your login.
A line in `/etc/pam.d/passwd` keeps the two the same when you run `passwd`; if root
resets your password, change the keyring's password yourself.

Use Noctalia's panels to pair Bluetooth devices and pick audio outputs.

Sway logs: `~/.local/state/sway.log`. System logs: `svlogtail`.

## Power

TLP uses its performance profile on AC and power-saver on battery
(`etc/tlp.d/99-power-source.conf`). CPU turbo boost is on in the performance
and balanced profiles and off in power-saver. It must also be enabled in the
BIOS (Dell: Performance > Intel TurboBoost); if `grep -w ida /proc/cpuinfo`
prints nothing, the firmware has it disabled.

## Firefox

`install.sh` copies `etc/firefox/policies/policies.json` to `/etc`, so Firefox
starts with these defaults in every profile:

- Off: AI features, telemetry, search suggestions, Firefox Suggest, password
  saving, address and card autofill, picture-in-picture, split view, and sponsored
  content and widgets on the new tab page.
- On: DRM playback, Global Privacy Control ("do not sell or share my data"),
  compact density, a warning before closing several tabs, the bookmarks toolbar,
  and the home button.
- uBlock Origin is installed at the first start with a network connection, and is
  allowed in private windows.

Telemetry and autofill are locked. uBlock Origin can be disabled but not removed,
and the home button comes back at the next start if you remove it. Everything
else can be changed in Firefox, which shows a "managed by your organization"
notice because of the policies.

To change a default, edit the file, rerun `install.sh`, and restart Firefox.
`about:policies` lists the active policies and any errors; look there after major
updates too, which can rename settings. Without the file, most settings go back
to Firefox's own defaults, but the bookmarks toolbar stays visible.

Bookmarks, logins, and other toolbar changes are not in this repository.

## Apps

The dotfiles document the apps they configure:
[mpv](https://github.com/simple-sketch/dotfiles-stow/tree/main/mpv),
[buku bookmarks](https://github.com/simple-sketch/dotfiles-stow/tree/main/buku),
[newsboat](https://github.com/simple-sketch/dotfiles-stow/tree/main/newsboat),
and [Zed](https://github.com/simple-sketch/dotfiles-stow/tree/main/zed).

Super+O opens sway-overview, or Noctalia's window switcher until phase 2 has built
it. To update it, change `OVERVIEW_COMMIT` in `post-install.sh` and rerun that
script.

mpv-mpris is not installed: the media keys and Noctalia's media controls
(MPRIS) do not reach mpv.

## Maintenance

`sysupdate` (from the dotfiles) updates the system and lists what is left to do.
Void keeps old kernels, and a full `/boot` breaks updates: after a good reboot,
run `vkpurge list`, then `sudo vkpurge rm <version>`.

Nothing here backs up your files. For example, with
[restic](https://restic.net) on an external disk:

```sh
sudo xbps-install restic
restic init --repo /path/to/backup            # once
restic --repo /path/to/backup backup ~ --exclude ~/.cache
```
