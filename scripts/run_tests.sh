#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# run_tests.sh - run compiled TinyRV32 testbenches and report accurately.
#
#   scripts/run_tests.sh                 run every build/tb_*.vvp
#   scripts/run_tests.sh tb_alu tb_cpu   run only the named testbenches
#
# Normally invoked through `make test` (which compiles first). A testbench
# passes only if ALL of the following hold, so a crash, a hang-up, a silent
# early exit or a swallowed failure can never be reported as a pass:
#   * a compiled build/<name>.vvp exists and vvp exits with status 0
#   * its output contains the line "RESULT: PASS"
#   * its output contains no "[FAIL]" line and no WARNING/ERROR/FATAL line
#   * its summary line reports at least one check
# The full output of every run is kept in build/<name>.out.
# -----------------------------------------------------------------------------
set -u

cd "$(dirname "$0")/.."

BUILD="${BUILD:-build}"
VVP="${VVP:-vvp}"

if [ "$#" -gt 0 ]; then
  benches=("$@")
else
  benches=()
  for f in "$BUILD"/tb_*.vvp; do
    [ -e "$f" ] && benches+=("$(basename "$f" .vvp)")
  done
fi

if [ "${#benches[@]}" -eq 0 ]; then
  echo "error: no compiled testbenches found in $BUILD/ - run 'make compile' first" >&2
  exit 2
fi

printf '%-26s %10s  %s\n' "TESTBENCH" "CHECKS" "RESULT"
printf '%-26s %10s  %s\n' "---------" "------" "------"

total_checks=0
failed=()

for name in "${benches[@]}"; do
  vvp_file="$BUILD/$name.vvp"
  out_file="$BUILD/$name.out"
  reason=""

  if [ ! -f "$vvp_file" ]; then
    reason="not compiled ($vvp_file missing)"
    checks="-"
  else
    "$VVP" -n "$vvp_file" > "$out_file" 2>&1
    status=$?

    checks=$(sed -n 's/^==== .*: \([0-9][0-9]*\) checks, [0-9][0-9]* failures ====$/\1/p' "$out_file" | tail -1)
    checks="${checks:-0}"

    if   [ "$status" -ne 0 ];                          then reason="vvp exit status $status"
    elif ! grep -q '^RESULT: PASS$' "$out_file";       then reason="no 'RESULT: PASS' line"
    elif grep -q '^\[FAIL\]' "$out_file";              then reason="failing checks"
    elif grep -Eq '^(WARNING|ERROR|FATAL)' "$out_file"; then reason="simulator warning/error"
    elif [ "$checks" -eq 0 ];                          then reason="zero checks executed"
    fi
  fi

  if [ -z "$reason" ]; then
    printf '%-26s %10s  PASS\n' "$name" "$checks"
    total_checks=$((total_checks + checks))
  else
    printf '%-26s %10s  FAIL (%s)\n' "$name" "$checks" "$reason"
    failed+=("$name")
    if [ -f "$out_file" ]; then
      grep -E '^(\[FAIL\]|WARNING|ERROR|FATAL|RESULT)' "$out_file" | head -20 | sed 's/^/    | /'
    fi
  fi
done

echo
if [ "${#failed[@]}" -eq 0 ]; then
  echo "ALL ${#benches[@]} TESTBENCHES PASSED ($total_checks checks)"
  exit 0
fi

echo "${#failed[@]} of ${#benches[@]} TESTBENCHES FAILED: ${failed[*]}"
echo "Full logs: $BUILD/<testbench>.out"
exit 1
