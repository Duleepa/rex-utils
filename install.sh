#!/bin/bash
# Install rex-tabs for the current user. No sudo. Safe to run again.
set -eu
set -o pipefail

usage() {
  cat <<'USAGE'
Usage: ./install.sh [options]

  --prefix DIR   install the CLI into DIR/bin (default: $HOME/.local)
  --no-skill     do not install the Claude Code skill
  --no-rex-ui    do not install the Rex palette actions
  --init-lua     add require("rex_tabs") to Rex's init.lua
  --force        replace modified files, saving each as <file>.bak first
  -h, --help     show this help
USAGE
}

say() { printf '%s\n' "$*"; }
warn() { printf 'install: %s\n' "$*" >&2; }
die() { code=$1; shift; warn "$*"; exit "$code"; }

abspath() {
  case $1 in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s/%s\n' "$PWD" "$1" ;;
  esac
}

prefix=$HOME/.local
skill=1
rex_ui=1
init_lua=0
force=0
while [ $# -gt 0 ]; do
  case $1 in
    --prefix) [ $# -ge 2 ] && [ -n "$2" ] || die 2 "--prefix needs a directory"; prefix=$2; shift ;;
    --prefix=?*) prefix=${1#--prefix=} ;;
    --no-skill) skill=0 ;;
    --no-rex-ui) rex_ui=0 ;;
    --init-lua) init_lua=1 ;;
    --force) force=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die 2 "unknown option: $1" ;;
  esac
  shift
done
[ "$init_lua" = 0 ] || [ "$rex_ui" = 1 ] || die 2 "--init-lua cannot be used with --no-rex-ui"

src=$(cd "$(dirname "$0")" && pwd)
prefix=$(abspath "${prefix%/}")
cli=$prefix/bin/rex-tabs
config=$(abspath "${XDG_CONFIG_HOME:-$HOME/.config}")
data=$(abspath "${XDG_DATA_HOME:-$HOME/.local/share}")/rex-tabs
manifest=$data/manifest
lua=$config/rex/rex_tabs.lua
init=$config/rex/init.lua
skill_file=$(abspath "$HOME")/.claude/skills/rex-tabs/SKILL.md

sha() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum < "$1" | cut -c 1-64
  else
    shasum -a 256 < "$1" | cut -c 1-64
  fi
}

# Hash recorded for a path, or nothing.
recorded() {
  [ -f "$manifest" ] || return 0
  P=$1 awk 'substr($0, 67) == ENVIRON["P"] { print substr($0, 1, 64) }' "$manifest"
}

record() {
  line="$(sha "$1")  $1"
  if [ -f "$manifest" ] && grep -qxF -- "$line" "$manifest"; then return 0; fi
  mkdir -p "$data"
  {
    if [ -f "$manifest" ]; then P=$1 awk 'substr($0, 67) != ENVIRON["P"]' "$manifest"; fi
    printf '%s\n' "$line"
  } > "$manifest.tmp"
  mv -f "$manifest.tmp" "$manifest"
}

backup() {
  bak=$1.bak
  n=1
  while [ -e "$bak" ] || [ -L "$bak" ]; do bak=$1.bak.$n; n=$((n + 1)); done
  if [ -e "$1" ]; then cp -p "$1" "$bak"; else mv "$1" "$bak"; fi
  say "saved     $bak"
}

conflicts=0
# put SOURCE DEST MODE
put() {
  if [ -d "$2" ]; then
    warn "$2 is a directory; not touched"
    conflicts=1
    return 0
  fi
  if [ -e "$2" ] || [ -L "$2" ]; then
    if cmp -s "$1" "$2"; then
      if [ "$3" = 755 ] && [ ! -x "$2" ]; then chmod 755 "$2"; fi
      # A symlink is the user's own arrangement: never claim it for uninstall.
      [ -L "$2" ] || record "$2"
      say "unchanged $2"
      return 0
    fi
    if [ ! -L "$2" ] && [ "$(recorded "$2")" = "$(sha "$2")" ]; then
      :
    elif [ "$force" = 1 ]; then
      backup "$2"
    else
      warn "$2 was modified or not installed by rex-tabs; not touched (--force replaces it)"
      conflicts=1
      return 0
    fi
  fi
  mkdir -p "$(dirname "$2")"
  part=$(mktemp "$(dirname "$2")/.rex-tabs.XXXXXX")
  cat "$1" > "$part"
  chmod "$3" "$part"
  mv -f "$part" "$2"
  record "$2"
  say "installed $2"
}

# Body of a double-quoted Lua string.
lua_escape() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# Replace the placeholder string literals with absolute paths.
render_lua() {
  TABS="\"$(lua_escape "$cli")\"" REX="\"$(lua_escape "$rex")\"" awk '
    function sub_all(s, from, to,    out, i) {
      out = ""
      while ((i = index(s, from)) > 0) {
        out = out substr(s, 1, i - 1) to
        s = substr(s, i + length(from))
      }
      return out s
    }
    {
      q = sprintf("%c", 39)
      $0 = sub_all($0, "\"@@REX_TABS@@\"", ENVIRON["TABS"])
      $0 = sub_all($0, q "@@REX_TABS@@" q, ENVIRON["TABS"])
      $0 = sub_all($0, "\"@@REX@@\"", ENVIRON["REX"])
      $0 = sub_all($0, q "@@REX@@" q, ENVIRON["REX"])
      print
    }' "$src/rex/rex_tabs.lua"
}

start_mark='-- >>> rex-tabs >>>'
end_mark='-- <<< rex-tabs <<<'

setup_init_lua() {
  if [ -f "$init" ]; then
    if grep -qxF -- "$start_mark" "$init" ||
       grep -Eq "^[[:space:]]*[^-]*require[[:space:]]*\(?[[:space:]]*[\"']rex_tabs[\"']" "$init"; then
      say "unchanged $init (already loads rex_tabs)"
      return 0
    fi
  fi
  consent=$init_lua
  if [ "$consent" = 0 ] && [ -t 0 ] && [ -t 1 ]; then
    printf 'Add require("rex_tabs") to %s? [y/N] ' "$init"
    answer=
    read -r answer || true
    case $answer in [yY]|[yY][eE][sS]) consent=1 ;; esac
  fi
  if [ "$consent" = 0 ]; then
    say "To load the palette actions, add this line to $init:"
    say '  require("rex_tabs")'
    return 0
  fi
  created=0
  [ -e "$init" ] || created=1
  mkdir -p "$(dirname "$init")"
  # With no final newline in the file, the block gets one before it and none
  # after it, so uninstall can restore the file exactly.
  if [ -s "$init" ] && [ -n "$(tail -c 1 "$init")" ]; then
    printf '\n%s\nrequire("rex_tabs")\n%s' "$start_mark" "$end_mark" >> "$init"
  else
    printf '%s\nrequire("rex_tabs")\n%s\n' "$start_mark" "$end_mark" >> "$init"
  fi
  # A file created here is recorded so that uninstall can delete it.
  [ "$created" = 0 ] || record "$init"
  say "updated   $init"
}

# Check every source and dependency before writing anything.
[ -f "$src/bin/rex-tabs" ] || die 1 "missing $src/bin/rex-tabs"
[ "$skill" = 0 ] || [ -f "$src/skills/rex-tabs/SKILL.md" ] || die 1 "missing $src/skills/rex-tabs/SKILL.md"
rex=
if [ "$rex_ui" = 1 ]; then
  [ -f "$src/rex/rex_tabs.lua" ] || die 1 "missing $src/rex/rex_tabs.lua"
  rex=$(PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin" \
    command -v "${REX_TABS_REX:-rex}") ||
    die 7 "rex not found; install it, set REX_TABS_REX, or use --no-rex-ui"
  rex=$(abspath "$rex")
fi
command -v jq >/dev/null 2>&1 || warn "jq not found; rex-tabs needs it to run"

put "$src/bin/rex-tabs" "$cli" 755
[ "$skill" = 0 ] || put "$src/skills/rex-tabs/SKILL.md" "$skill_file" 644
if [ "$rex_ui" = 1 ]; then
  rendered=$(mktemp "${TMPDIR:-/tmp}/rex-tabs.XXXXXX")
  trap 'rm -f "$rendered"' EXIT
  render_lua > "$rendered"
  put "$rendered" "$lua" 644
  if [ -f "$lua" ]; then
    setup_init_lua
    say "Then apply the change yourself: rex config reload"
  fi
fi

case ":$PATH:" in
  *":$prefix/bin:"*) ;;
  *) say "Note: $prefix/bin is not on your PATH." ;;
esac

if [ "$conflicts" != 0 ]; then
  warn "some files were not updated"
  exit 4
fi
