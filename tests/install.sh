#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Tests for install.sh. They install into a temporary root with a fake
# systemctl and need no root.
set -euo pipefail

PROJECT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
INSTALL="$PROJECT_DIR/install.sh"
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/verimark-install-test.XXXXXX")
FAKE_ROOT="$TEST_ROOT/root"
COMMAND_LOG="$TEST_ROOT/systemctl.log"
failures=0

cleanup() {
  rm -rf -- "$TEST_ROOT"
}
trap cleanup EXIT

pass() {
  printf 'ok - %s\n' "$1"
}

fail() {
  printf 'not ok - %s\n' "$1" >&2
  failures=$((failures + 1))
}

check() {
  local description=$1
  shift
  if "$@"; then
    pass "$description"
  else
    fail "$description"
  fi
}

mode_of() {
  stat --format=%a "$1"
}

cat > "$TEST_ROOT/systemctl" <<EOF
#!/usr/bin/env bash
printf 'systemctl %s\n' "\$*" >> "$COMMAND_LOG"
EOF
chmod +x "$TEST_ROOT/systemctl"
printf 'fake library\n' > "$TEST_ROOT/libfprint-2.so.2.0.0"
printf 'fake pairing\n' > "$TEST_ROOT/pairing.bin"

run_install() {
  VERIMARK_ROOT="$FAKE_ROOT" VERIMARK_SYSTEMCTL="$TEST_ROOT/systemctl" \
    bash "$INSTALL" "$@" > "$TEST_ROOT/output.log" 2>&1
}

drop_in="$FAKE_ROOT/etc/systemd/system/fprintd.service.d/verimark-it.conf"
lib_dir="$FAKE_ROOT/usr/local/lib/verimark-it"
pairing="$FAKE_ROOT/var/lib/fprint/verimark-it/pairing.bin"

# Install with a pairing file.
check 'install exits 0' run_install \
  --library "$TEST_ROOT/libfprint-2.so.2.0.0" --pairing "$TEST_ROOT/pairing.bin"
check 'library is copied' cmp --quiet "$TEST_ROOT/libfprint-2.so.2.0.0" "$lib_dir/libfprint-2.so.2.0.0"
check 'soname link points at the library' \
  test "$(readlink "$lib_dir/libfprint-2.so.2")" = libfprint-2.so.2.0.0
check 'pairing file is copied' cmp --quiet "$TEST_ROOT/pairing.bin" "$pairing"
check 'pairing file is mode 600' test "$(mode_of "$pairing")" = 600
check 'pairing directory is mode 700' test "$(mode_of "$(dirname -- "$pairing")")" = 700
check 'drop-in sets LD_LIBRARY_PATH' \
  grep --quiet --fixed-strings 'Environment=LD_LIBRARY_PATH=/usr/local/lib/verimark-it' "$drop_in"
check 'drop-in sets the pairing file' \
  grep --quiet --fixed-strings \
  'Environment=SYNA_TLSMOC_PERSISTENT_DATA_FILE=/var/lib/fprint/verimark-it/pairing.bin' "$drop_in"
check 'install reloads systemd' grep --quiet --fixed-strings 'systemctl daemon-reload' "$COMMAND_LOG"
check 'install restarts fprintd' \
  grep --quiet --fixed-strings 'systemctl try-restart fprintd.service' "$COMMAND_LOG"

# A missing library must fail before anything changes.
rm -rf -- "$FAKE_ROOT"
if run_install --library "$TEST_ROOT/missing.so"; then
  fail 'missing library fails'
else
  pass 'missing library fails'
fi
check 'missing library leaves no drop-in' test ! -e "$drop_in"

# Uninstall keeps the pairing file, purge removes it.
run_install --library "$TEST_ROOT/libfprint-2.so.2.0.0" --pairing "$TEST_ROOT/pairing.bin"
check 'uninstall exits 0' run_install --uninstall
check 'uninstall removes the drop-in' test ! -e "$drop_in"
check 'uninstall removes the library' test ! -e "$lib_dir"
check 'uninstall keeps the pairing file' test -f "$pairing"
check 'purge exits 0' run_install --purge
check 'purge removes the pairing file' test ! -e "$pairing"

# Without root, --status cannot read the 0700 state directory. It must not
# report the pairing file as missing then.
run_install --library "$TEST_ROOT/libfprint-2.so.2.0.0" --pairing "$TEST_ROOT/pairing.bin"
chmod 000 "$(dirname -- "$pairing")"
check 'status exits 0 for an unreadable state directory' run_install --status
check 'status reports an unreadable pairing file as unknown' \
  grep --quiet --extended-regexp '^unknown +/var/lib/fprint/verimark-it/pairing.bin' "$TEST_ROOT/output.log"
chmod 700 "$(dirname -- "$pairing")"

if [[ "$failures" -ne 0 ]]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all tests passed\n'
