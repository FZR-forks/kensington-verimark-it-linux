#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Nesswit
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Static checks for the shell scripts: shellcheck, and the SPDX license
# header that every script of this project must carry.
set -o errexit
set -o nounset
set -o pipefail
if [[ "${TRACE-0}" == "1" ]]; then
  set -o xtrace
fi

PROJECT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
readonly PROJECT_DIR
failures=0

pass() {
  printf 'ok - %s\n' "$1"
}

fail() {
  printf 'not ok - %s\n' "$1" >&2
  failures=$((failures + 1))
}

scripts=(
  build.sh
  install.sh
  versions.env
  tests/arch.sh
  tests/build.sh
  tests/install.sh
  tests/lint.sh
  packaging/arch/PKGBUILD
  packaging/arch/verimark-it.install
)

command -v shellcheck > /dev/null || { printf 'lint.sh: shellcheck is missing\n' >&2; exit 1; }

cd -- "$PROJECT_DIR"
for script in "${scripts[@]}"; do
  options=(--external-sources --shell=bash)
  # makepkg reads the PKGBUILD variables and sets pkgdir and srcdir.
  if [[ "$script" == packaging/arch/* ]]; then
    options+=('--exclude=SC2034,SC2154')
  fi
  if shellcheck "${options[@]}" "$script"; then
    pass "shellcheck $script"
  else
    fail "shellcheck $script"
  fi
  if grep --quiet --line-regexp '# SPDX-License-Identifier: GPL-2.0-or-later' "$script"; then
    pass "SPDX header in $script"
  else
    fail "SPDX header in $script"
  fi
done

# Every script in the tree must be in the list above.
while IFS= read -r script; do
  script=${script#./}
  if [[ " ${scripts[*]} " == *" $script "* ]]; then
    pass "lint covers $script"
  else
    fail "lint covers $script"
  fi
done < <(git ls-files --cached --others --exclude-standard -- '*.sh' | sort)

if [[ "$failures" -ne 0 ]]; then
  printf '%d test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all tests passed\n'
