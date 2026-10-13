#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Tests for build.sh and the patches. Set VERIMARK_TEST_WORK_DIR to an
# existing work directory to skip the build.
set -euo pipefail

PROJECT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
failures=0

pass() {
  printf 'ok - %s\n' "$1"
}

fail() {
  printf 'not ok - %s\n' "$1" >&2
  failures=$((failures + 1))
}

# The patch files and the checksums in versions.env must agree, and every
# patch file must be listed, so that build.sh applies all of them.
check_patch_pins() {
  local entry name sum actual listed=()
  # shellcheck source=SCRIPTDIR/../versions.env
  source "$PROJECT_DIR/versions.env"
  for entry in "${VERIMARK_PATCHES[@]}"; do
    read -r name sum <<< "$entry"
    listed+=("$name")
    actual=$(sha256sum "$PROJECT_DIR/patches/$name" | cut --delimiter=' ' --fields=1)
    if [[ "$actual" == "$sum" ]]; then
      pass "pinned checksum matches $name"
    else
      fail "pinned checksum matches $name"
    fi
  done
  for name in "$PROJECT_DIR"/patches/*.patch; do
    name=$(basename -- "$name")
    if [[ " ${listed[*]} " == *" $name "* ]]; then
      pass "versions.env lists $name"
    else
      fail "versions.env lists $name"
    fi
  done
}

work_dir=${VERIMARK_TEST_WORK_DIR-}
if [[ -z "$work_dir" ]]; then
  work_dir=$(mktemp -d "${TMPDIR:-/tmp}/verimark-it-test.XXXXXX")
  trap 'rm -rf -- "$work_dir"' EXIT
fi

check_patch_pins

# build.sh must name a missing build tool before it clones anything.
check_missing_tool() {
  local fake_bin tool output status=0
  fake_bin=$(mktemp -d "${TMPDIR:-/tmp}/verimark-it-path.XXXXXX")
  for tool in bash env git ninja pkg-config dirname cut sha256sum rm mkdir; do
    if command -v "$tool" > /dev/null; then
      ln -s "$(command -v "$tool")" "$fake_bin/$tool"
    fi
  done
  output=$(PATH=$fake_bin "$fake_bin/bash" "$PROJECT_DIR/build.sh" \
    --work-dir "$fake_bin/work" 2>&1) || status=$?
  if [[ "$status" -ne 0 && "$output" == *meson* && ! -e "$fake_bin/work/src" ]]; then
    pass 'build.sh names a missing meson before it clones'
  else
    fail 'build.sh names a missing meson before it clones'
  fi
  rm -rf -- "$fake_bin"
}
check_missing_tool

if [[ -z "${VERIMARK_TEST_WORK_DIR-}" ]]; then
  if "$PROJECT_DIR/build.sh" --work-dir "$work_dir" > "$work_dir/build.log" 2>&1; then
    pass 'build.sh builds libfprint'
  else
    fail 'build.sh builds libfprint (see build.log)'
    tail -n 30 "$work_dir/build.log" >&2
    exit 1
  fi
fi

build_dir="$work_dir/build"
supported=$("$build_dir/libfprint/fprint-list-supported-devices")

# The VeriMark IT must be claimed by synatlsmoc, and the Desktop must stay.
for usb_id in 047d:8054 047d:00f2; do
  if grep --quiet --ignore-case "$usb_id" <<< "$supported"; then
    pass "synatlsmoc lists $usb_id"
  else
    fail "synatlsmoc lists $usb_id"
  fi
done

if meson test -C "$build_dir" --suite unit-tests > "$work_dir/unit-tests.log" 2>&1; then
  pass 'libfprint unit tests pass'
else
  fail 'libfprint unit tests pass'
  grep --extended-regexp 'FAIL|ERROR' "$work_dir/unit-tests.log" >&2 || true
fi

if [[ "$failures" -ne 0 ]]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all tests passed\n'
