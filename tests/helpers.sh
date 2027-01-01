# shellcheck shell=bash
# Shared setup and assertions. Source it; do not run it.
set -u

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BIN="$ROOT/bin/rex-tabs"
T=$(mktemp -d "${TMPDIR:-/tmp}/rex-tabs-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT

export FAKE_REX_DIR="$T/rex"
export REX_TABS_REX="$ROOT/tests/fake-rex/rex"
export REX_TABS_STATE="$T/state"

C1=block:00000000-0000-0000-0000-00000000000a
C2=block:00000000-0000-0000-0000-00000000000b
export REX_BLOCK=$C1

FAILS=0
PASSES=0

ok() { PASSES=$((PASSES + 1)); }
fail() { FAILS=$((FAILS + 1)); printf 'FAIL: %s\n' "$1" >&2; }
eq() { if [ "$1" = "$2" ]; then ok; else fail "$3: expected [$2] got [$1]"; fi; }
has() { case $1 in *"$2"*) ok ;; *) fail "$3: [$2] not in [$1]" ;; esac; }
hasnt() { case $1 in *"$2"*) fail "$3: [$2] found in [$1]" ;; *) ok ;; esac; }

# run ARGS...: runs rex-tabs under /bin/bash; sets OUT, ERR and RC.
run() {
  OUT=$(/bin/bash "$BIN" "$@" 2>"$T/err")
  RC=$?
  ERR=$(cat "$T/err")
}

dir_of() { printf '%s/blocks/%s' "$FAKE_REX_DIR" "${1#block:}"; }

add_block() { # BLOCK
  local d
  d=$(dir_of "$1")
  mkdir -p "$d"
  echo "session:s1" >"$d/session"
  echo "window:${1#block:}" >"$d/window"
  echo "a title" >"$d/title"
  echo '{"last_exit":null,"child":{"name":"fake","argv0":"fake"}}' >"$d/process.json"
  echo '{"records":[]}' >"$d/status.json"
}

# set_status BLOCK STATE [MSG] [UPDATED_AT] [KIND]
set_status() {
  jq -n --arg s "$2" --arg m "${3:-}" --arg u "${4:-2027-01-01T10:00:00Z}" --arg k "${5:-}" \
    '{records:[{state:$s,msg:$m,updated_at:$u,app:"fake"} + (if $k == "" then {} else {kind:$k} end)]}' \
    >"$(dir_of "$1")/status.json"
}
clear_status() { echo '{"records":[]}' >"$(dir_of "$1")/status.json"; }
set_exit() { printf '{"last_exit":{"exit_code":%s},"child":null}\n' "$2" >"$(dir_of "$1")/process.json"; }
close_block() { rm -rf "$(dir_of "$1")"; }

reset() {
  rm -rf "$FAKE_REX_DIR" "$REX_TABS_STATE"
  mkdir -p "$FAKE_REX_DIR/blocks"
  : >"$FAKE_REX_DIR/log"
  add_block "$C1"
  add_block "$C2"
}

# Block IDs for hand-made workers.
W1=block:00000000-0000-0000-0002-000000000001
W2=block:00000000-0000-0000-0002-000000000002

finish() {
  printf '%s: %d passed, %d failed\n' "$(basename "$0")" "$PASSES" "$FAILS"
  [ "$FAILS" -eq 0 ]
}

reset
