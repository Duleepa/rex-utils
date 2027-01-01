# shellcheck shell=bash
# Tab helpers and the usual three tabs. Source it after helpers.sh.

A=block:00000000-0000-0000-0003-00000000000a
B=block:00000000-0000-0000-0003-00000000000b
X=block:00000000-0000-0000-0003-00000000000c
ALL=session:s1

wid() { cat "$(dir_of "$1")/window"; }
label() { cat "$FAKE_REX_DIR/windows/$(wid "$1")/label" 2>/dev/null || { local w; w=$(wid "$1"); printf 'Window %s\n' "${w: -8}"; }; }
name_tab() { mkdir -p "$FAKE_REX_DIR/windows/$(wid "$1")"; printf '%s\n' "$2" >"$FAKE_REX_DIR/windows/$(wid "$1")/label"; }
auto() { local w; w=$(wid "$1"); printf 'Window %s' "${w: -8}"; }
join_tab() { cp "$(dir_of "$2")/window" "$(dir_of "$1")/window"; } # BLOCK into OTHER's tab
in_session() { echo "$2" >"$(dir_of "$1")/session"; }
# The tabs of a session in order, as labels.
tabs_are() {
  "$REX_TABS_REX" --autostart=false window ls -s "${1:-$ALL}" --json | jq -r '[.windows[].label] | join("|")'
}
set_order() { mkdir -p "$FAKE_REX_DIR/order"; local b; for b in "$@"; do wid "$b"; done >"$FAKE_REX_DIR/order/$ALL"; }
set_cwd() { printf '{"last_exit":null,"child":{"name":"fake","cwd":"%s"},"home":"/srv/me"}\n' "$2" >"$(dir_of "$1")/process.json"; }
spawned() { run spawn "$@" -- prog; S=${OUT#*	}; }
calls() { grep -cE "window (rename|move)" "$FAKE_REX_DIR/log"; }
state() { jq -c "$1" "$REX_TABS_STATE/tabs.json"; }

# C1 and C2 are tabs "planner" and automatic; X is a bystander.
setup() {
  reset
  add_block "$X"; name_tab "$X" other; name_tab "$C1" planner
  set_order "$C1" "$X" "$C2"
  : >"$FAKE_REX_DIR/log"
}
