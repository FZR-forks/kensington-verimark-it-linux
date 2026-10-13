#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Tests for packaging/arch: the PKGBUILD must use the same pins and paths as
# versions.env and install.sh. Set VERIMARK_TEST_MAKEPKG=1 to also run
# makepkg --nodeps, which builds the package.
set -o errexit
set -o nounset
set -o pipefail
if [[ "${TRACE-0}" == "1" ]]; then
  set -o xtrace
fi

PROJECT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
readonly PROJECT_DIR
readonly ARCH_DIR="$PROJECT_DIR/packaging/arch"
failures=0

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

if [[ ! -f "$ARCH_DIR/PKGBUILD" ]]; then
  fail 'packaging/arch/PKGBUILD exists'
  exit 1
fi

# shellcheck source=SCRIPTDIR/../versions.env
source "$PROJECT_DIR/versions.env"
# Read only the variables: the PKGBUILD functions would replace check().
_commit='' source=() sha256sums=()
pkgbuild_vars=$(bash -c 'source "$1" && declare -p _commit source sha256sums' _ "$ARCH_DIR/PKGBUILD")
eval "$pkgbuild_vars"

# Arch moved glib-mkenums, which the libfprint build runs, to glib2-devel.
check 'makedepends has glib2-devel' \
  grep --quiet --extended-regexp "^makedepends=\\(.*'glib2-devel'" "$ARCH_DIR/PKGBUILD"
# makepkg builds inside packaging/arch, so git must ignore its output.
check 'git ignores the makepkg output' \
  test "$(git -C "$PROJECT_DIR" check-ignore --no-index packaging/arch/src packaging/arch/pkg \
    packaging/arch/synaTudorMiS packaging/arch/.SRCINFO packaging/arch/verimark-it-1.0.0-1-x86_64.pkg.tar.zst \
    | wc -l)" -eq 5

check 'PKGBUILD pins the commit of versions.env' \
  test "$_commit" = "$SYNATUDORMIS_COMMIT"
check 'source and sha256sums have the same length' \
  test "${#source[@]}" -eq "${#sha256sums[@]}"

# Each local source must be in the package directory, and its checksum must
# match the file. Patches must come in the order and with the sums of
# versions.env.
patch_index=0
for i in "${!source[@]}"; do
  entry=${source[$i]}
  [[ "$entry" == *::* || "$entry" == *://* ]] && continue
  check "$entry has its sha256 in PKGBUILD" \
    test "$(sha256sum "$ARCH_DIR/$entry" | cut --delimiter=' ' --fields=1)" = "${sha256sums[$i]}"
  if [[ "$entry" == *.patch ]]; then
    read -r name sum <<< "${VERIMARK_PATCHES[$patch_index]}"
    check "$entry is patch $patch_index of versions.env" test "$entry" = "$name"
    check "$entry has the sum of versions.env" test "${sha256sums[$i]}" = "$sum"
    patch_index=$((patch_index + 1))
  fi
done
check 'PKGBUILD lists every patch' test "$patch_index" -eq "${#VERIMARK_PATCHES[@]}"

# The drop-in must give fprintd the packaged library and the same pairing
# file as install.sh.
drop_in="$ARCH_DIR/fprintd-verimark-it.conf"
check 'drop-in sets LD_LIBRARY_PATH to the packaged library' \
  grep --quiet --line-regexp 'Environment=LD_LIBRARY_PATH=/usr/lib/verimark-it' "$drop_in"
pairing_dir=$(sed --quiet 's/^readonly STATE_DIR=//p' "$PROJECT_DIR/install.sh")
check 'drop-in sets the pairing file of install.sh' \
  grep --quiet --line-regexp \
  "Environment=SYNA_TLSMOC_PERSISTENT_DATA_FILE=$pairing_dir/pairing.bin" "$drop_in"
check 'tmpfiles.d creates the pairing directory as 0700' \
  grep --quiet --line-regexp "d $pairing_dir 0700 root root -" "$ARCH_DIR/verimark-it.tmpfiles"

# The pacman hook must restart fprintd after the systemd daemon-reload hook
# (30-systemd-daemon-reload-system.hook), and only when this package changes.
hook="$ARCH_DIR/verimark-it.hook"
check 'hook runs after the daemon-reload hook' \
  test -f "$hook" -a "$(grep --count --line-regexp 'When = PostTransaction' "$hook" 2> /dev/null)" -eq 1
check 'hook targets the library and the drop-in' \
  grep --quiet --line-regexp 'Target = usr/lib/systemd/system/fprintd.service.d/verimark-it.conf' "$hook"
check 'hook restarts fprintd only if it runs' \
  grep --quiet --line-regexp 'Exec = /usr/bin/systemctl try-restart fprintd.service' "$hook"
# pacman does not run a hook of the package that it removes, so the removal
# restarts fprintd from post_remove instead.
check 'hook does not claim to run on removal' \
  test "$(grep --count --line-regexp 'Operation = Remove' "$hook")" -eq 0
remove_body=$(sed --quiet '/^post_remove()/,/^}/p' "$ARCH_DIR/verimark-it.install")
check 'post_remove reloads systemd and restarts fprintd' \
  grep --quiet 'systemctl daemon-reload.*systemctl try-restart fprintd.service' <<< "${remove_body//$'\n'/ }"

if [[ "${VERIMARK_TEST_MAKEPKG-0}" == "1" ]]; then
  build_dir=$(mktemp -d "${TMPDIR:-/tmp}/verimark-arch-test.XXXXXX")
  trap 'rm -rf -- "$build_dir"' EXIT
  cp -L -- "$ARCH_DIR"/* "$build_dir/"
  if (cd -- "$build_dir" && makepkg --nodeps --noconfirm > makepkg.log 2>&1); then
    pass 'makepkg builds the package'
    package=$(find "$build_dir" -maxdepth 1 -name 'verimark-it-*.pkg.tar.*' | head -n 1)
    contents=$(bsdtar --list --file "$package")
    for path in usr/lib/verimark-it/libfprint-2.so.2 \
      usr/lib/systemd/system/fprintd.service.d/verimark-it.conf \
      usr/lib/tmpfiles.d/verimark-it.conf \
      usr/share/libalpm/hooks/90-verimark-it.hook; do
      check "package contains $path" grep --quiet --line-regexp "$path" <<< "$contents"
    done
  else
    fail 'makepkg builds the package'
    tail -n 30 "$build_dir/makepkg.log" >&2
  fi
fi

if [[ "$failures" -ne 0 ]]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all tests passed\n'
