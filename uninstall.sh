#!/bin/bash
# Remove what install.sh installed. Modified files are kept.
set -eu
set -o pipefail

usage() {
  cat <<'USAGE'
Usage: ./uninstall.sh [--purge-state]

  --purge-state  also delete rex-tabs state (worker records and watch cursors)
  -h, --help     show this help
USAGE
}

say() { printf '%s\n' "$*"; }
warn() { printf 'uninstall: %s\n' "$*" >&2; }

purge=0
while [ $# -gt 0 ]; do
  case $1 in
    --purge-state) purge=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; warn "unknown option: $1"; exit 2 ;;
  esac
  shift
done

abspath() {
  case $1 in
    /*) printf '%s\n' "$1" ;;
    *) printf '%s/%s\n' "$PWD" "$1" ;;
  esac
}

config=$(abspath "${XDG_CONFIG_HOME:-$HOME/.config}")
data=$(abspath "${XDG_DATA_HOME:-$HOME/.local/share}")/rex-tabs
manifest=$data/manifest
init=$config/rex/init.lua
state=${REX_TABS_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/rex-tabs}
start_mark='-- >>> rex-tabs >>>'
end_mark='-- <<< rex-tabs <<<'

sha() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum < "$1" | cut -c 1-64
  else
    shasum -a 256 < "$1" | cut -c 1-64
  fi
}

# Put tab names back while we still can. tabs.json lists what was changed; if it
# is gone, the worker records still show which tabs carry a mark.
root=$(cd "$(dirname "$0")" && pwd)
marked=0
records=("$state"/workers/*.json)
if [ -f "$state/tabs.json" ] || [ -f "${records[0]}" ]; then
  if REX_TABS_STATE=$state /bin/bash "$root/bin/rex-tabs" marks clear; then
    say "removed tab marks"
  else
    marked=1
    warn "some tabs may still be marked; with Rex running: $root/bin/rex-tabs marks clear"
  fi
fi

if [ -f "$manifest" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    hash=${line:0:64}
    path=${line:66}
    case $path in /*) ;; *) continue ;; esac
    [ -e "$path" ] || [ -L "$path" ] || continue
    if [ -f "$path" ] && [ ! -L "$path" ] && [ "$(sha "$path")" = "$hash" ]; then
      rm -f "$path"
      say "removed $path"
      # Only directories that are ours by name, and only when empty.
      dir=$(dirname "$path")
      case $dir in */rex-tabs) rmdir "$dir" 2>/dev/null || true ;; esac
    elif [ "$path" != "$init" ]; then
      warn "kept modified file $path"
    fi
  done < "$manifest"
  rm -f "$manifest"
  rmdir "$data" 2>/dev/null || true
else
  say "no manifest at $manifest; no files to remove"
fi

# Remove the marked block, leaving every other byte as it was.
if [ -f "$init" ] && grep -qxF -- "$start_mark" "$init"; then
  first=$(S=$start_mark awk '$0 == ENVIRON["S"] { print NR; exit }' "$init")
  last=$(E=$end_mark awk -v from="$first" 'NR > from && $0 == ENVIRON["E"] { print NR; exit }' "$init")
  if [ -z "$last" ]; then
    warn "$init has a start marker but no end marker; not touched"
  else
    # install.sh added a newline before the block if the file had none at its
    # end; the block then has none after it.
    added=0
    if [ -n "$(tail -c 1 "$init")" ] && [ "$last" = "$(awk 'END { print NR }' "$init")" ]; then
      added=1
    fi
    rest=$(mktemp "${TMPDIR:-/tmp}/rex-tabs.XXXXXX")
    trap 'rm -f "$rest" "$rest.head"' EXIT
    : > "$rest.head"
    if [ "$first" -gt 1 ]; then head -n $((first - 1)) "$init" > "$rest.head"; fi
    if [ "$added" = 1 ] && [ -s "$rest.head" ]; then
      head -c $(($(wc -c < "$rest.head") - 1)) "$rest.head" > "$rest"
    else
      cat "$rest.head" > "$rest"
    fi
    tail -n +$((last + 1)) "$init" >> "$rest"
    # Write in place so that a symlinked init.lua stays a symlink.
    cat "$rest" > "$init"
    say "removed the rex-tabs block from $init"
    say "Apply the change yourself: rex config reload"
  fi
fi

if [ "$purge" = 1 ]; then
  if [ -d "$state" ]; then
    # Delete only what rex-tabs creates, in case REX_TABS_STATE is shared.
    rm -rf "$state/names" "$state/seen" "$state/watch" "$state/tabs.lock"
    rm -f "$state/marks-off"
    # If tabs may still be marked, keep what is needed to put them back: the
    # original names, or without them the worker records.
    if [ "$marked" = 0 ]; then rm -rf "$state/workers" "$state/tabs.json"
    elif [ -f "$state/tabs.json" ]; then rm -rf "$state/workers"
    fi
    rmdir "$state" 2>/dev/null || warn "kept $state: it holds other files"
    say "purged state in $state"
  fi
elif [ -d "$state" ]; then
  say "kept state in $state (--purge-state removes it)"
fi
