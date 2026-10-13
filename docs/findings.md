# VeriMark IT findings

The VeriMark IT (`047d:8054`) speaks the same Synaptics Tudor protocol on the
same endpoints as the sensors that `synatlsmoc` already supports. It needed a
USB ID entry, the pairing file, and two Kensington firmware quirks.

## Device

Observed on a reader with firmware 10.1.

- USB: one interface (class `0xff`) with bulk OUT `0x01`, bulk IN `0x81`, and
  interrupt IN `0x83`. No kernel driver binds it.
- Version reply (`0x01`): firmware 10.1, product `A` (not a bootloader),
  provision state 3.
- A reader that another computer used can keep that TLS session. Its first
  reply is then a TLS alert record (`15 03 03 ...`).
- Pairing (`0x93`) and the TLS handshake work as in stock `synatlsmoc`. The
  sensor certificate verifies against the firmware 10.1 key in
  `sensor_public_keys.h`.
- Enrollment takes 7 samples. `get_image_metrics` returns `0x0401` (not
  supported).
- Pairing does not delete templates that another computer enrolled. They keep
  their template slots. libfprint does not list them, because they have no
  libfprint payload.
- Template info reply (`0xa0`, after the status): flags (2 bytes), parent id
  (16, the all-0xff cache id), user id (16), unknown (12), object size
  (u32 LE).
- A delete of a user object (`0xa3`, type 1) also deletes its templates and
  payloads. The reader answers `0xa4 80` and `0xa4 81` with `0x0403`.

## Windows driver

Analyzed with REA and Ghidra: Kensington driver 6.0.20.1123,
`synaWudfBioUsb123.dll` (sha256 `b8213182f7445a564bcf189a6308a295ab25e08934be4d69905fc3656b5ed5c7`).
Its INF binds `047d:8054` and `06cb:00d6`.

- Transport: WinUSB bulk reads and writes only. Unlike the VeriMark Desktop
  driver, it has no EP0 command path.
- Keys: it holds only the two firmware 10.1 keys of `sensor_public_keys.h`.
- Pairing: opcode `0x93` with one 400-byte certificate, as in
  `synatlsmoc`.
- The analysis found no branch on the PID.
- Delete (`stiTudorDeleteEnrollment`, `0x1800936e0`): `0xa4 80`, template
  info, delete of the user object only, `0xa4 81`. It ignores the replies to
  `0xa4 80` and `0xa4 81`.
- Cleanup: it sends `0xa4 01` only when deleted users exist and no user slot
  is free.

## Not verified

- `06cb:00d6` probably works with the same patches, because the same Windows
  driver serves it. It is not in the driver table, because no such reader was
  available.
