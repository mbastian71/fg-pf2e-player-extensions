#!/usr/bin/env bash
# Runs the offline tests of all extensions (plain Lua with a stub database; FG isn't needed).
set -uo pipefail
cd "$(dirname "$0")/.."
rc=0
for t in tests/*.lua; do
  n=$(basename "$t" .lua)
  if out=$(lua "$t" extensions/"$n"/scripts/*.lua 2>&1) && ! grep -q '^FAIL' <<<"$out"; then
    echo "$n: $(grep -c '^ok' <<<"$out") checks passed"
  else
    echo "$n: FAILED"; grep -v '^ok' <<<"$out"; rc=1
  fi
done
exit $rc
