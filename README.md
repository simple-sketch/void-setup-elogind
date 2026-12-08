# Void Linux · Sway + Noctalia

Sets up an Intel desktop with Sway, Noctalia, elogind, PipeWire, Bluetooth,
iwd, chrony time sync, cronie, and a weekly SSD TRIM job
(`/etc/cron.weekly/fstrim`). Clones [dotfiles-stow](https://github.com/simple-sketch/dotfiles-stow)
to `~/dotfiles-stow` and links the configuration with GNU Stow.

## Install

Requires **Void Linux x86_64 glibc**, an Intel GPU, working networking,
and a normal user with `sudo`. Do not combine this setup with seatd or turnstile.

Run as your normal user:

```sh
./install.sh
sudo reboot
```

Log in on **tty1** to start Sway automatically. The installer can be rerun
if a download fails.

## Simplified installer

For a smaller, straightforward version of the full desktop setup:

```sh
./install-simple.sh
sudo reboot
```

Run as your normal user, **not** with `sudo`. The original `install.sh` is
unchanged. Both scripts target the same Intel / x86_64 glibc desktop.

It installs the same packages, services, and dotfiles as `install.sh`, but
reads them from data files instead of keeping them in the script:

| Path             | Contents                                       |
| ---------------- | ---------------------------------------------- |
| `packages/*.txt` | XBPS packages, installed in one transaction    |
| `flatpak.txt`    | Flathub apps, installed system-wide            |
| `services.txt`   | runit services to enable (iwd is enabled last) |
| `etc/`           | Files copied to `/etc` when missing            |
| `check.sh`       | Read-only check of the finished setup          |

Add or remove a package by editing a list; `#` starts a comment. These files
are used only by `install-simple.sh` and `check.sh`.

It stops if a conflicting service is enabled (seatd, turnstiled, acpid, or
another syslog, NTP, cron, or network daemon). It verifies the
UniversalRepository key fingerprint before adding the repository. Reruns are
safe: existing `/etc` files and the dotfiles checkout are kept, and default
shell/editor files are moved to `~/.dotfiles-backup/<date>/` before stowing.
There is no automatic rollback: fix the reported problem and rerun.

As its **last** step it replaces `wpa_supplicant` with iwd, so Wi-Fi drops only
after all downloads; after reboot, reconnect in Noctalia or with `iwctl`.

It ends by running `./check.sh`, which only reads and reports `ok` or `FAIL`
for services, Intel microcode in the initramfs, groups, `/etc` files, PAM,
D-Bus, and the Sway startup. After reboot, connect Wi-Fi and run it again in a
terminal inside Sway to also check the session, PipeWire, iwd, and chrony:

```sh
./check.sh
```

It exits 1 if anything failed; fix that item and rerun. Right after boot,
chrony may need a minute to sync the clock.

The optional fonts script remains separate.

## Wi-Fi

An enabled `wpa_supplicant` is left running to avoid dropping your connection.
To switch to iwd afterward, use Ethernet or be prepared to reconnect:

```sh
sudo sv -w 15 stop wpa_supplicant
sudo rm /var/service/wpa_supplicant
sudo ln -s /etc/sv/iwd /var/service/iwd
until sudo sv status iwd >/dev/null 2>&1; do sleep 1; done
sudo sv up iwd
sudo iwctl
```

To switch during installation instead, use `IWD_SWITCH=force ./install.sh`
only with Ethernet available or iwd already configured.

## Sound and Bluetooth

Use Noctalia's panels to pair Bluetooth devices and select audio outputs.
For music, choose the headset's A2DP profile when available.

The login profile launches `dbus-run-session sway`. Sway's config starts
`~/.config/sway/scripts/audio/start-audio.sh`, which stops audio when Sway exits.
The `pipewire` Stow package owns the WirePlumber and pipewire-pulse drop-ins;
the installer migrates its old example-file links to that package without
replacing unrelated configuration.

Do not run a separate PulseAudio server alongside PipeWire. Reboot once
after updating an old setup.

## Checks

```sh
sudo sv status dbus elogind bluetoothd chronyd cronie
chronyc tracking
loginctl session-status
wpctl status
bluetoothctl show
```

Sway startup logs: `~/.local/state/sway.log`. System logs: `svlogtail`.

## Optional

```sh
./install_fonts.sh  # fonts
```
