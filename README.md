# Kensington VeriMark IT on Linux

Fingerprint login on Linux for the Kensington VeriMark IT USB fingerprint key
(`047d:8054`).

The project builds libfprint with the `synatlsmoc` driver from
[vojtapl/synaTudorMiS](https://github.com/vojtapl/synaTudorMiS) and five
patches. A systemd drop-in gives fprintd that library. The packaged libfprint
stays unchanged. [docs/findings.md](docs/findings.md) describes the protocol.

## Supported hardware

| Reader | USB ID | State |
|---|---|---|
| Kensington VeriMark IT | `047d:8054` | Tested (firmware 10.1) |
| Kensington VeriMark Desktop | `047d:00f2` | Supported by patch `0001`, not tested here |

## Warnings

- The first open pairs the reader with this computer. This replaces the Windows
  pairing, so Windows may need a new enrollment.
- The pairing file `/var/lib/fprint/verimark-it/pairing.bin` holds the private
  key of the pairing. Keep it root-only and never publish it.
- Pairing does not delete fingerprints that another computer enrolled. They
  keep their slots in the reader's small template store. Delete them on that
  computer before the Linux pairing.
- Keep a password login as a fallback.

## Install on Arch Linux

`packaging/arch` holds a PKGBUILD. paru or yay installs the build
dependencies, builds the package, and installs it:

```bash
git clone https://github.com/FZR-forks/kensington-verimark-it-linux.git
cd kensington-verimark-it-linux
paru -Bi packaging/arch    # or, with yay 12 or later: yay -Bi packaging/arch
```

`cd packaging/arch && makepkg -si` works without an AUR helper. Then enroll
and test a finger:

```bash
fprintd-enroll
fprintd-verify
```

The package installs the library to `/usr/lib/verimark-it`, a drop-in for
`fprintd.service`, and a tmpfiles.d entry for the pairing directory. The package
restarts fprintd after pacman installs, upgrades, or removes it. The
official `libfprint` package stays installed. `sudo pacman -R verimark-it`
removes the package and keeps the pairing file.

## Install on other distributions

Get the source:

```bash
git clone https://github.com/FZR-forks/kensington-verimark-it-linux.git
cd kensington-verimark-it-linux
```

Requirements: systemd, fprintd 1.94 or later, the fprintd PAM module, and
these build dependencies:

| Distribution | Packages |
|---|---|
| Ubuntu 24.04, Debian | `git gcc meson ninja-build pkgconf libglib2.0-dev libgusb-dev libcairo2-dev libssl-dev` |
| Fedora | `gcc git meson ninja-build glib2-devel libgusb-devel cairo-devel openssl-devel` |

This project tested only the Ubuntu list. Build on the computer that runs
fprintd. The build needs no root.

```bash
./build.sh
sudo ./install.sh
fprintd-enroll
fprintd-verify
```

`build.sh` clones the pinned source, checks and applies the patches, and
builds into `work/`. `install.sh` does these steps:

1. It copies the library to `/usr/local/lib/verimark-it`.
2. It writes `/etc/systemd/system/fprintd.service.d/verimark-it.conf`, which
   sets `LD_LIBRARY_PATH` and `SYNA_TLSMOC_PERSISTENT_DATA_FILE` for fprintd.
3. It restarts fprintd.

Use either the Arch package or `install.sh`, not both. The drop-in of
`install.sh` in `/etc` replaces the drop-in of the package.

fprintd pairs the reader on the first open. To reuse an existing pairing,
pass `--pairing FILE` to `install.sh`.

## Faster reader startup

This fork skips the routine USB reset on the VeriMark IT. It releases the
USB interface after use and keeps the TLS session in the same device object.
On the next open the driver checks the sensor's session status and sends an
encrypted event configuration command before reporting success. Each
authentication still requires a new capture and match. Unplugging the reader
or restarting fprintd discards the host session.

On Fedora with `/usr/libexec/fprintd`, the optional drop-in below keeps
fprintd resident after its first use so idle timeouts do not discard the
session. USB autosuspend remains enabled. Install after the main driver:

```bash
sudo install -Dm644 packaging/fedora/verimark-keepalive.conf /etc/systemd/system/fprintd.service.d/verimark-keepalive.conf
sudo systemctl daemon-reload
sudo systemctl restart fprintd
```

To undo this optional change, remove only that drop-in and run the two
systemctl commands again. Do this before uninstalling the driver.

With one enrolled reader and Python GObject bindings installed, run
`python3 tests/reader-latency.py` and touch the reader when it prints
`finger-needed`. Compare the first run after restarting fprintd, an immediate
repeat, and another after USB autosuspend. Times start at the claim request
and exclude GNOME dialog rendering. Keep fingers off the reader for a
negative test. It should time out without a match.

## Enable fingerprint login

- Debian and Ubuntu: `sudo pam-auth-update`, then select "Fingerprint
  authentication".
- Fedora: `sudo authselect enable-feature with-fingerprint`.
- Arch Linux: KDE Plasma 6 unlocks the lock screen with a fingerprint
  without changes. For a login, follow the
  [Arch Wiki](https://wiki.archlinux.org/title/Fprint), for example
  [SDDM](https://wiki.archlinux.org/title/SDDM#Using_a_fingerprint_reader).
  Plasma Login Manager takes the same two lines in a copy of
  `/usr/lib/pam.d/plasmalogin` at `/etc/pam.d/plasmalogin`.

Do not add `pam_fprintd.so` as `sufficient` to `sudo`, `su`, or polkit. A
background process can then get root with a touch that the user meant for
something else
([CVE-2024-37408](https://nvd.nist.gov/vuln/detail/CVE-2024-37408)).

Keep a root shell open while you test a PAM change. A broken PAM file can
lock you out.

## Update and uninstall

On Arch Linux, run `git pull` and the install command again. On other
distributions, run `git pull`, `./build.sh`, and `sudo ./install.sh` again.
The pairing and the enrolled fingerprints stay.

| Command | Result |
|---|---|
| `sudo ./install.sh --status` | Shows the installed files. |
| `sudo ./install.sh --uninstall` | Removes the library and the drop-in. Keeps the pairing file. |
| `sudo ./install.sh --purge` | Also removes the pairing file. |

Run `fprintd-delete "$USER"` before `--purge`. Without the pairing file, the
computer cannot delete the fingerprints from the reader.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `fprintd-list "$USER"` shows no device | Check that `systemctl show fprintd -p Environment` shows `LD_LIBRARY_PATH`, and read `journalctl -u fprintd`. |
| `transfer timed out` during enrollment | The reader waits 60 seconds for each touch. Run the command again. |
| The open fails after another computer used the reader | Unplug and plug in the reader. |

For a debug log, run `sudo systemctl edit fprintd`, add
`Environment=G_MESSAGES_DEBUG=all` under `[Service]`, and restart fprintd.

## Tests

```bash
tests/lint.sh      # shellcheck and SPDX headers
tests/install.sh   # install.sh against a temporary root
tests/arch.sh      # PKGBUILD pins and paths, VERIMARK_TEST_MAKEPKG=1 also builds it
tests/build.sh     # patch pins, build, USB ID table, libfprint unit tests
```

`VERIMARK_TEST_WORK_DIR=work tests/build.sh` reuses an existing build.
[docs/testing.md](docs/testing.md) covers the hardware tests.

## Patches

| Patch | Source | Purpose |
|---|---|---|
| `0001` | [Uriziel01/kensington-verimark-desktop-linux](https://github.com/Uriziel01/kensington-verimark-desktop-linux) @ `ffea8f6` | VeriMark Desktop EP0 transport, pairing file |
| `0002` | [SShadowS/verimark-linux-driver](https://github.com/SShadowS/verimark-linux-driver) @ `1239ab8` | Pairing on the first open |
| `0003` | this project | VeriMark IT support |
| `0004` | this project | Fingerprint delete that leaves no user object behind |
| `0005` | FZR-forks | Faster VeriMark IT startup and TLS session reuse |

## License

The patches in `patches/` change libfprint and stay under
[LGPL-2.1-or-later](LICENSES/LGPL-2.1-or-later.txt), like libfprint. All other
files are under [GPL-2.0-or-later](COPYING).

This project contains no Kensington or Synaptics software. The Windows driver
was only analyzed for interoperability.

## Credits

- [vojtapl/synaTudorMiS](https://github.com/vojtapl/synaTudorMiS): the
  `synatlsmoc` driver
- [Uriziel01/kensington-verimark-desktop-linux](https://github.com/Uriziel01/kensington-verimark-desktop-linux)
  and [SShadowS/verimark-linux-driver](https://github.com/SShadowS/verimark-linux-driver):
  VeriMark Desktop support
- [Reverse Engineering the Kensington VeriMark Fingerprint Scanner](https://blog.inexplicity.de/reverse-engineering-the-kensington-verimark-fingerprint-scanner.html)
