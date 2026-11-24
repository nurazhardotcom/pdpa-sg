#!/bin/sh
# smoke-cli.sh -- prove the built binary's flags reach MAIN, not SBCL's runtime.
#
#   sh lisp/test/smoke-cli.sh [path-to-binary]
#
# SBCL's save-lisp-and-die defaults :save-runtime-options to nil, and with nil
# the saved runtime parses argv before the entry point runs: it answers
# --version and --help with SBCL's own banner and usage, while -V and -h fall
# through to MAIN.  The result looks half alive, and a test suite that only ever
# calls the binary with --target never notices.  This one does.
set -eu

BIN=${1:-bin/pdpa-sg}
VERSION=$(cat VERSION 2>/dev/null || echo unknown)
failed=0

check() {
  label=$1
  needle=$2
  shift 2
  if ! out=$("$BIN" "$@" 2>&1); then
    printf 'FAIL %-32s exit != 0: %s\n' "$label" "$(printf '%s' "$out" | head -1)"
    failed=1
    return
  fi
  case $out in
    *"$needle"*)
      printf 'ok   %-32s %s\n' "$label" "$needle"
      ;;
    *)
      printf 'FAIL %-32s exit=0 but output lacks: %s\n' "$label" "$needle"
      printf '     got: %s\n' "$(printf '%s' "$out" | head -1)"
      failed=1
      ;;
  esac
}

check '--version'  "pdpa-sg $VERSION"        --version
check '-V'         "pdpa-sg $VERSION"        -V
check '--help'     'Usage: pdpa-sg --target' --help
check '-h'         'Usage: pdpa-sg --target' -h
check '--end-runtime-options --version' "pdpa-sg $VERSION" --end-runtime-options --version

# Regression guard: an SBCL banner means the runtime answered instead of MAIN.
out=$("$BIN" --version 2>&1)
case $out in
  SBCL*)
    printf 'FAIL %-32s runtime intercepted it: %s\n' 'runtime guard' "$(printf '%s' "$out" | head -1)"
    failed=1
    ;;
  *)
    printf 'ok   %-32s answered by pdpa-sg, not SBCL\n' 'runtime guard'
    ;;
esac

exit $failed
