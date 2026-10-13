# Hardware tests

## Results

A VeriMark IT with firmware 10.1 passed these steps.

| Step | Setup | Result |
|---|---|---|
| Install of the Arch package (`paru -Bi packaging/arch`) | CachyOS, fprintd 1.94.5 | OK. The pacman hook restarted fprintd, and fprintd got the drop-in environment. |
| Pairing, and an open with the stored pairing | Arch package | OK, also after `systemctl restart fprintd` |
| `fprintd-enroll` | Arch package | OK after 7 touches |
| `fprintd-verify` | Arch package | match for the enrolled finger, no match for another finger |
| `sudo` with `pam_fprintd.so` | Arch package | authenticates the enrolled finger. After 3 failed matches with another finger, `sudo` asks for the password. |
| KDE Plasma 6 lock screen | Arch package | unlocks with the enrolled finger, stays locked with another finger |
| Plasma Login Manager login (`/etc/pam.d/plasmalogin` as in the Arch Wiki for SDDM) | Arch package | logs in with the enrolled finger or with the password |
| `pacman -R verimark-it` while fprintd runs | Arch package | `post_remove` restarted fprintd. The pairing file stayed. |
| Reinstall after the removal | Arch package | verify matched with the stored pairing and the enrolled finger |
| PAM identify with 2 enrolled fingers (`pamtester`) | `install.sh`, fprintd 1.94.3 | authenticates either finger |
| `fprintd-delete` | `install.sh`, fprintd 1.94.3 | deletes the user, template, and payload objects |

Not tested:

- `install.sh` with systemd
- suspend and resume, and unplugging the reader during an operation
- the VeriMark Desktop (`047d:00f2`) with patch `0004`

## Run the libfprint examples

The examples talk to the reader directly, without fprintd. They need root to
claim the USB interface. Stop fprintd first, because only one process can
claim the reader.

The examples keep their print list in the current directory, so run them in
the root-only directory `work/state`:

```bash
state=$PWD/work/state
sudo install -d -m 700 "$state"
sudo env --chdir="$state" SYNA_TLSMOC_PERSISTENT_DATA_FILE="$state/pairing.bin" \
  "$PWD/work/build/examples/enroll"   # choose a finger, then touch the reader 7 times
sudo env --chdir="$state" SYNA_TLSMOC_PERSISTENT_DATA_FILE="$state/pairing.bin" \
  "$PWD/work/build/examples/verify"
```

## Test fprintd and PAM

The PAM service file below exists for the test only, so the system PAM
configuration stays unchanged. `pamtester` comes from the package of the same
name.

```bash
sudo ./install.sh --pairing work/state/pairing.bin
sudo fprintd-enroll -f right-index-finger "$USER"
sudo fprintd-verify -f right-index-finger "$USER"
printf 'auth required pam_fprintd.so max-tries=1 timeout=30\naccount required pam_permit.so\n' \
  | sudo tee /etc/pam.d/verimark-test
sudo pamtester verimark-test "$USER" authenticate
sudo fprintd-delete "$USER"
sudo rm /etc/pam.d/verimark-test
```

## Automated test coverage

The unit test `synatlsmoc-db2` covers the template info parser of patch
`0004`. The enroll stage count, the image metrics quirk, and the delete
sequence need the reader, so only the hardware test covers them.
