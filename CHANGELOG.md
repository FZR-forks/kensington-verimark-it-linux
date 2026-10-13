# Changelog

## 1.0.0 - 2026-10-13

- Support for the Kensington VeriMark IT (`047d:8054`) through patch `0003`.
- Patch `0004`: a fingerprint delete no longer leaves a user object on the
  reader.
- `build.sh` builds libfprint from a pinned commit with sha256-pinned patches.
- `install.sh` installs the library for fprintd through a systemd drop-in,
  with `--status`, `--uninstall`, and `--purge`.
- `packaging/arch/PKGBUILD` builds an Arch Linux package that installs next
  to the official `libfprint`.

Known limitations:

- `install.sh` has no hardware test with systemd yet. The Arch package
  passed a hardware test on CachyOS, including login and removal.
- The VeriMark Desktop (`047d:00f2`) was not tested with patch `0004`.
- `06cb:00d6` is not in the driver table.
