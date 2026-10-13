#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Give fprintd the patched libfprint through a systemd drop-in. The packaged
# libfprint stays unchanged.
set -o errexit
set -o nounset
set -o pipefail
if [[ "${TRACE-0}" == "1" ]]; then
  set -o xtrace
fi

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
readonly SCRIPT_DIR

# VERIMARK_ROOT and VERIMARK_SYSTEMCTL exist for the tests only.
readonly ROOT=${VERIMARK_ROOT-}
readonly SYSTEMCTL=${VERIMARK_SYSTEMCTL:-systemctl}
readonly LIB_DIR=/usr/local/lib/verimark-it
readonly STATE_DIR=/var/lib/fprint/verimark-it
readonly PAIRING_FILE=$STATE_DIR/pairing.bin
readonly DROP_IN=/etc/systemd/system/fprintd.service.d/verimark-it.conf
readonly LIBRARY_NAME=libfprint-2.so.2.0.0

usage() {
  cat <<'EOF'
Usage: sudo install.sh [--library FILE] [--pairing FILE]
       sudo install.sh --status | --uninstall | --purge

Install the patched libfprint for fprintd.

Options:
  --library FILE  The patched libfprint-2.so.2.0.0
                  (default: work/build/libfprint/libfprint-2.so.2.0.0
                  next to install.sh).
  --pairing FILE  Copy an existing pairing file (for example
                  work/state/pairing.bin). Without it, the first
                  fprintd open pairs the reader again.
  --status        Show what is installed.
  --uninstall     Remove the library and the drop-in. Keep the pairing file.
  --purge         --uninstall, and also remove the pairing file.
  -h, --help      Show this help.
EOF
}

die() {
  printf 'install.sh: %s\n' "$1" >&2
  exit 1
}

reload_fprintd() {
  "$SYSTEMCTL" daemon-reload
  "$SYSTEMCTL" try-restart fprintd.service
}

write_drop_in() {
  install -d -m 755 "$(dirname -- "$ROOT$DROP_IN")"
  cat > "$ROOT$DROP_IN" <<EOF
# Installed by verimark-it/install.sh. Remove with install.sh --uninstall.
[Service]
Environment=LD_LIBRARY_PATH=$LIB_DIR
Environment=SYNA_TLSMOC_PERSISTENT_DATA_FILE=$PAIRING_FILE
EOF
  chmod 644 "$ROOT$DROP_IN"
}

do_install() {
  local library=$1 pairing=$2
  [[ -f "$library" ]] || die "library not found: $library (run build.sh first)"
  if [[ -n "$pairing" && ! -f "$pairing" ]]; then
    die "pairing file not found: $pairing"
  fi

  install -d -m 755 "$ROOT$LIB_DIR"
  install -m 755 "$library" "$ROOT$LIB_DIR/$LIBRARY_NAME"
  ln -sfn "$LIBRARY_NAME" "$ROOT$LIB_DIR/libfprint-2.so.2"

  # The pairing file holds the private key of the pairing.
  install -d -m 700 "$ROOT$STATE_DIR"
  if [[ -n "$pairing" ]]; then
    install -m 600 "$pairing" "$ROOT$PAIRING_FILE"
  fi

  write_drop_in
  reload_fprintd
  printf 'installed. Enroll with: fprintd-enroll\n'
}

do_uninstall() {
  local purge=$1
  rm -f -- "$ROOT$DROP_IN"
  rm -rf -- "$ROOT$LIB_DIR"
  if [[ "$purge" == true ]]; then
    rm -rf -- "$ROOT$STATE_DIR"
  fi
  reload_fprintd
  printf 'uninstalled%s.\n' "$([[ "$purge" == true ]] && printf ', pairing removed')"
}

show_status() {
  local path parent
  for path in "$LIB_DIR/$LIBRARY_NAME" "$DROP_IN" "$PAIRING_FILE"; do
    parent=$(dirname -- "$ROOT$path")
    if [[ -e "$ROOT$path" ]]; then
      printf 'present  %s\n' "$path"
    elif [[ -d "$parent" && ! -x "$parent" ]]; then
      # The state directory is 0700, so only root can look inside.
      printf 'unknown  %s (run as root)\n' "$path"
    else
      printf 'missing  %s\n' "$path"
    fi
  done
}

main() {
  local action=install library="$SCRIPT_DIR/work/build/libfprint/$LIBRARY_NAME" pairing=''
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --library)
        [[ $# -ge 2 ]] || die '--library needs a value'
        library=$2
        shift 2
        ;;
      --pairing)
        [[ $# -ge 2 ]] || die '--pairing needs a value'
        pairing=$2
        shift 2
        ;;
      --status) action=status; shift ;;
      --uninstall) action=uninstall; shift ;;
      --purge) action=purge; shift ;;
      -h | --help | help) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
  done

  if [[ "$action" != status && -z "$ROOT" && "$(id -u)" -ne 0 ]]; then
    die 'run as root (sudo)'
  fi

  case "$action" in
    install) do_install "$library" "$pairing" ;;
    uninstall) do_uninstall false ;;
    purge) do_uninstall true ;;
    status) show_status ;;
  esac
}

main "$@"
