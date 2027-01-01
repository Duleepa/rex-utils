#!/bin/bash
# install.sh and uninstall.sh against a temporary HOME and placeholder sources.
set -u
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/rex-tabs-test.XXXXXX") || exit 1
tmp=$(cd "$tmp" && pwd -P)
trap 'rm -rf "$tmp"' EXIT

unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME REX_TABS_STATE REX_TABS_REX

fails=0
check() { # DESCRIPTION COMMAND...
  what=$1; shift
  "$@" || { echo "FAIL: $what" >&2; fails=$((fails + 1)); }
}
status() { # EXPECTED COMMAND...
  want=$1; shift
  "$@" > "$tmp/out" 2>&1 < /dev/null
  got=$?
  [ "$got" = "$want" ] && return 0
  echo "  exit $got, wanted $want:" >&2
  sed 's/^/  /' "$tmp/out" >&2
  return 1
}
missing() { [ ! -e "$1" ] && [ ! -L "$1" ]; }
has() { grep -qF -- "$2" "$1"; }

# Rex stub: records any call. The installer must never make one.
mkdir -p "$tmp/stub bin"
cat > "$tmp/stub bin/rex" <<STUB
#!/bin/bash
echo "\$*" >> "$tmp/rex.log"
STUB
chmod +x "$tmp/stub bin/rex"
PATH="$tmp/stub bin:$PATH"

src="$tmp/repo copy"
mkdir -p "$src/bin" "$src/skills/rex-tabs" "$src/rex"
cp "$repo/install.sh" "$repo/uninstall.sh" "$src/"
printf '#!/bin/bash\necho one\n' > "$src/bin/rex-tabs"
printf 'skill one\n' > "$src/skills/rex-tabs/SKILL.md"
cat > "$src/rex/rex_tabs.lua" <<'LUA'
local tabs = "@@REX_TABS@@"
local rex_bin = '@@REX@@'
LUA

install() { /bin/bash "$src/install.sh" "$@"; }
uninstall() { /bin/bash "$src/uninstall.sh" "$@"; }

new_home() {
  export HOME="$tmp/$1"
  mkdir -p "$HOME"
  cli="$HOME/.local/bin/rex-tabs"
  skill="$HOME/.claude/skills/rex-tabs/SKILL.md"
  lua="$HOME/.config/rex/rex_tabs.lua"
  init="$HOME/.config/rex/init.lua"
  manifest="$HOME/.local/share/rex-tabs/manifest"
}
snapshot() { (cd "$HOME" && find . -type f -exec ls -li {} + | sort -k 2; cat "$manifest"); }

# Fresh install, HOME with spaces.
new_home "my home"
check "first install" status 0 install
check "CLI installed and executable" test -x "$cli"
check "skill installed" cmp -s "$skill" "$src/skills/rex-tabs/SKILL.md"
check "CLI path substituted" has "$lua" "local tabs = \"$cli\""
check "rex path substituted" has "$lua" "local rex_bin = \"$tmp/stub bin/rex\""
check "init.lua not created without consent" missing "$init"
check "require line printed" has "$tmp/out" 'require("rex_tabs")'
check "manifest lists three files" test "$(wc -l < "$manifest" | tr -d ' ')" = 3

before=$(snapshot)
check "second install" status 0 install
check "second install changes nothing" test "$before" = "$(snapshot)"

# An unmodified file is upgraded.
printf '#!/bin/bash\necho two\n' > "$src/bin/rex-tabs"
check "upgrade" status 0 install
check "CLI upgraded" cmp -s "$cli" "$src/bin/rex-tabs"

# Modified files are preserved.
for f in "$cli" "$skill" "$lua"; do echo "# mine" >> "$f"; cp "$f" "$f.mine"; done
check "install over modified files exits 4" status 4 install
for f in "$cli" "$skill" "$lua"; do check "preserved $f" cmp -s "$f" "$f.mine"; done
check "uninstall with modified files" status 0 uninstall
for f in "$cli" "$skill" "$lua"; do check "uninstall kept $f" cmp -s "$f" "$f.mine"; done

# --force saves backups and never overwrites an older one.
check "forced install" status 0 install --force
check "backup holds the old CLI" cmp -s "$cli.bak" "$cli.mine"
check "forced CLI replaced" cmp -s "$cli" "$src/bin/rex-tabs"
echo "# again" >> "$cli"
check "second forced install" status 0 install --force
check "first backup untouched" cmp -s "$cli.bak" "$cli.mine"
check "second backup written" test -f "$cli.bak.1"

# init.lua: added only with consent, restored byte for byte.
for case in newline no-newline empty blank-lines; do
  new_home "init $case"
  mkdir -p "$(dirname "$init")"
  case $case in
    newline) printf 'local a = 1\n' > "$init" ;;
    no-newline) printf 'local a = 1' > "$init" ;;
    empty) : > "$init" ;;
    blank-lines) printf '\n-- mine\n\n\n' > "$init" ;;
  esac
  cp "$init" "$tmp/init.orig"
  check "$case: install without consent" status 0 install
  check "$case: init.lua untouched" cmp -s "$init" "$tmp/init.orig"
  check "$case: install --init-lua" status 0 install --init-lua
  check "$case: require added" has "$init" 'require("rex_tabs")'
  cp "$init" "$tmp/init.added"
  check "$case: repeat --init-lua" status 0 install --init-lua
  check "$case: block added once" cmp -s "$init" "$tmp/init.added"
  check "$case: uninstall" status 0 uninstall
  check "$case: init.lua restored" cmp -s "$init" "$tmp/init.orig"
  check "$case: CLI removed" missing "$cli"
  check "$case: lua removed" missing "$lua"
  check "$case: skill directory removed" missing "$(dirname "$skill")"
  check "$case: manifest removed" missing "$manifest"
done

# Text added after the block survives uninstall.
new_home "appended"
mkdir -p "$(dirname "$init")"
printf 'a()' > "$init"
check "appended: install" status 0 install --init-lua
printf '\nb()\n' >> "$init"
check "appended: uninstall" status 0 uninstall
printf 'a()\nb()\n' > "$tmp/init.want"
check "appended: only the block removed" cmp -s "$init" "$tmp/init.want"

# An init.lua the installer created is deleted again.
new_home "created"
check "created: install" status 0 install --init-lua
check "created: init.lua exists" test -f "$init"
check "created: uninstall" status 0 uninstall
check "created: init.lua deleted" missing "$init"

# A require the user wrote is not duplicated, and a symlinked init.lua stays one.
new_home "own require"
mkdir -p "$(dirname "$init")"
echo "require 'rex_tabs'" > "$init"
cp "$init" "$tmp/init.orig"
check "own require: install" status 0 install --init-lua
check "own require: untouched" cmp -s "$init" "$tmp/init.orig"
new_home "linked"
mkdir -p "$(dirname "$init")"
echo "x()" > "$HOME/dotfile.lua"
ln -s "$HOME/dotfile.lua" "$init"
check "linked: install" status 0 install --init-lua
check "linked: uninstall" status 0 uninstall
check "linked: still a symlink" test -L "$init"
check "linked: target restored" test "$(cat "$HOME/dotfile.lua")" = "x()"

# Options.
new_home "options"
check "prefix and skips" status 0 install --prefix "$HOME/pre fix" --no-skill --no-rex-ui
check "prefix used" test -x "$HOME/pre fix/bin/rex-tabs"
check "no skill" missing "$skill"
check "no lua" missing "$lua"
check "prefix uninstall" status 0 uninstall
check "prefix CLI removed" missing "$HOME/pre fix/bin/rex-tabs"
check "unknown option" status 2 install --nope
check "prefix without value" status 2 install --prefix
check "conflicting options" status 2 install --no-rex-ui --init-lua
check "unknown uninstall option" status 2 uninstall --nope
export REX_TABS_REX="$tmp/no such rex"
check "missing rex" status 7 install
check "missing rex writes nothing" missing "$cli"
unset REX_TABS_REX

# Characters that need escaping in a Lua string.
new_home 'q"uote\slash'
check "odd HOME: install" status 0 install
want=$(printf '%s' "$cli" | sed 's/\\/\\\\/g; s/"/\\"/g')
check "odd HOME: path escaped" has "$lua" "local tabs = \"$want\""
check "odd HOME: uninstall" status 0 uninstall
check "odd HOME: removed" missing "$cli"

# State survives unless purged; purge leaves unrelated files alone.
new_home "state"
mkdir -p "$HOME/.local/state/rex-tabs/workers"
check "state: install" status 0 install
check "state: uninstall" status 0 uninstall
check "state kept" test -d "$HOME/.local/state/rex-tabs/workers"
check "state: purge" status 0 uninstall --purge-state
check "state purged" missing "$HOME/.local/state/rex-tabs"
export REX_TABS_STATE="$HOME/shared"
mkdir -p "$REX_TABS_STATE/workers"
echo keep > "$REX_TABS_STATE/other"
check "shared state: purge" status 0 uninstall --purge-state
check "shared state: own data removed" missing "$REX_TABS_STATE/workers"
check "shared state: other file kept" test -f "$REX_TABS_STATE/other"
unset REX_TABS_STATE

# Tab marks are removed before the command goes, with the repo's copy of it.
new_home "marks"
state="$HOME/.local/state/rex-tabs"
printf '#!/bin/bash\necho "$REX_TABS_STATE $*" >>"%s"\n[ ! -e "%s" ]\n' "$tmp/marks.log" "$tmp/marks.fail" > "$src/bin/rex-tabs"
mkdir -p "$state/workers"
check "marks: install" status 0 install
check "no mark state: uninstall" status 0 uninstall
check "no mark state: nothing to clear" missing "$tmp/marks.log"
echo '{}' > "$state/tabs.json"; : > "$state/marks-off"
check "marks: reinstall" status 0 install
check "marks: purge" status 0 uninstall --purge-state
check "marks cleared first" test "$(cat "$tmp/marks.log")" = "$state marks clear"
check "marks: state purged" missing "$state"
mkdir -p "$state/workers"; echo '{}' > "$state/tabs.json"; : > "$tmp/marks.fail"
check "marks: install again" status 0 install
check "failed clear: uninstall still succeeds" status 0 uninstall --purge-state
check "failed clear: warns" has "$tmp/out" "marks clear"
check "failed clear: original names kept" test -f "$state/tabs.json"
check "failed clear: records purged" missing "$state/workers"

# Without tabs.json the records are what identifies marked tabs.
rm -rf "$state" "$tmp/marks.log" "$tmp/marks.fail"
mkdir -p "$state/workers"; echo '{}' > "$state/workers/a.json"
check "records only: install" status 0 install
check "records only: uninstall" status 0 uninstall
check "records only: marks cleared" test "$(cat "$tmp/marks.log")" = "$state marks clear"
: > "$tmp/marks.fail"
check "records only, failing: install" status 0 install
check "records only, failing: purge" status 0 uninstall --purge-state
check "records only, failing: records kept" test -f "$state/workers/a.json"

check "rex was never called" missing "$tmp/rex.log"

if [ "$fails" != 0 ]; then
  echo "install: $fails failed" >&2
  exit 1
fi
echo "install: ok"
