#!/bin/bash
# Run every tests/test_*.sh with /bin/bash. Needs no Rex server.
set -u
cd "$(dirname "$0")/.." || exit 1

failed=
count=0
for t in tests/test_*.sh; do
  [ -f "$t" ] || continue
  count=$((count + 1))
  printf '== %s\n' "$t"
  /bin/bash "$t" || failed="$failed $t"
done

if [ "$count" = 0 ]; then
  echo "no tests found" >&2
  exit 1
fi
if [ -n "$failed" ]; then
  echo "FAILED:$failed" >&2
  exit 1
fi
echo "all $count test files passed"
