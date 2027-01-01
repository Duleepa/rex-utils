#!/bin/bash
# No personal data: fail on home-directory paths and email addresses in any
# file but LICENSE. The patterns are written so they do not match this file.
set -u
cd "$(dirname "$0")/.." || exit 1

home_re='(/(Users|home)/|[A-Za-z]:\\Users\\)[A-Za-z0-9._-]+'
mail_re='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
re="$home_re|$mail_re"

# The patterns must catch samples, assembled here so the file stays clean.
for sample in "/Us""ers/someone/x" "/ho""me/someone" "someone@""example.com"; do
  printf '%s\n' "$sample" | grep -Eq -- "$re" || { echo "hygiene: pattern misses $sample" >&2; exit 1; }
done

files() {
  if [ "$(git rev-parse --show-toplevel 2>/dev/null)" = "$(pwd -P)" ]; then
    git ls-files -z --cached --others --exclude-standard
  else
    find . -name .git -prune -o -type f -print0
  fi
}

bad=0
while IFS= read -r -d '' f; do
  f=${f#./}
  [ "$f" != LICENSE ] && [ -f "$f" ] || continue
  if hits=$(grep -nIE -- "$re" "$f"); then
    printf '%s\n' "$hits" | while IFS= read -r hit; do printf '%s:%s\n' "$f" "$hit" >&2; done
    bad=1
  fi
done < <(files)

if [ "$bad" != 0 ]; then
  echo "hygiene: home-directory paths or email addresses found" >&2
  exit 1
fi
echo "hygiene: ok"
