#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Build libfprint with the synatlsmoc driver and the VeriMark patches.
# The build needs no root and writes only to the work directory.
set -o errexit
set -o nounset
set -o pipefail
if [[ "${TRACE-0}" == "1" ]]; then
  set -o xtrace
fi

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
readonly SCRIPT_DIR

usage() {
  cat <<'EOF'
Usage: build.sh [--work-dir DIR] [--clean]

Clone the pinned synaTudorMiS source, check and apply the patches in
patches/, and build libfprint with the synatlsmoc driver.

Options:
  --work-dir DIR  Put the source and the build in DIR
                  (default: work/ next to build.sh).
  --clean         Remove the work directory and exit.
  -h, --help      Show this help.

Results:
  DIR/build/libfprint/libfprint-2.so.2.0.0   the patched library
  DIR/build/examples/{enroll,verify,...}     the libfprint examples
EOF
}

die() {
  printf 'build.sh: %s\n' "$1" >&2
  exit 1
}

# Name every missing tool and library before the clone, so that a failed
# build does not leave a half-prepared work directory.
check_requirements() {
  local tool module missing=()
  for tool in git meson ninja pkg-config cc sha256sum; do
    command -v "$tool" > /dev/null || missing+=("$tool")
  done
  if command -v pkg-config > /dev/null; then
    for module in glib-2.0 gio-unix-2.0 gobject-2.0 gusb openssl; do
      pkg-config --exists "$module" || missing+=("pkg-config module $module")
    done
  fi
  if [[ ${#missing[@]} -gt 0 ]]; then
    printf 'build.sh: missing build requirement: %s\n' "${missing[@]}" >&2
    die 'install the build dependencies listed in README.md'
  fi
}

# Check every patch against its pinned sha256 before git applies it.
apply_patches() {
  local source_dir=$1 entry name sum actual
  for entry in "${VERIMARK_PATCHES[@]}"; do
    read -r name sum <<< "$entry"
    actual=$(sha256sum "$SCRIPT_DIR/patches/$name" | cut --delimiter=' ' --fields=1)
    [[ "$actual" == "$sum" ]] || die "checksum mismatch: $name"
    git -C "$source_dir" apply "$SCRIPT_DIR/patches/$name"
    printf 'applied %s\n' "$name"
  done
}

prepare_source() {
  local source_dir=$1
  rm -rf -- "$source_dir"
  git clone --quiet "$SYNATUDORMIS_REPOSITORY" "$source_dir"
  git -C "$source_dir" -c advice.detachedHead=false checkout --quiet "$SYNATUDORMIS_COMMIT"
  apply_patches "$source_dir"
}

build() {
  local source_dir=$1 build_dir=$2
  rm -rf -- "$build_dir"
  meson setup "$build_dir" "$source_dir/libfprint/libfprint" \
    -Ddrivers=synatlsmoc,virtual_image,virtual_device,virtual_device_storage \
    -Ddoc=false -Dintrospection=false -Dgtk-examples=false \
    -Dudev_rules=disabled -Dudev_hwdb=disabled
  ninja -C "$build_dir"
}

main() {
  local work_dir="$SCRIPT_DIR/work" clean=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --work-dir)
        [[ $# -ge 2 ]] || die '--work-dir needs a value'
        work_dir=$2
        shift 2
        ;;
      --clean) clean=true; shift ;;
      -h | --help | help) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
  done

  if [[ "$clean" == true ]]; then
    rm -rf -- "$work_dir"
    exit 0
  fi

  # shellcheck source=SCRIPTDIR/versions.env
  source "$SCRIPT_DIR/versions.env"
  check_requirements
  mkdir -p "$work_dir"
  prepare_source "$work_dir/src"
  build "$work_dir/src" "$work_dir/build"
}

main "$@"
