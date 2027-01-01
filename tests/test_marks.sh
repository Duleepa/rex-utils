#!/bin/bash
# Tab marks: names, order, restore, user renames, shared tabs, failures.
. "$(dirname "$0")/helpers.sh"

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

# ---- names and order -----------------------------------------------------

setup
spawned api; S1=$S
eq "$RC:$OUT" "0:api	$S1" "spawn output is unchanged"
eq "$(label "$C1")" "◆ Controller · planner" "controller mark"
eq "$(label "$S1")" "↳ api" "worker mark"
spawned web; S2=$S
add_block "$A"; name_tab "$A" "my shell"
run adopt "$A" --name sh; eq "$RC:$OUT" "0:sh	$A" "adopt output"
eq "$(tabs_are)" "◆ Controller · planner|↳ api|↳ web|↳ sh|other|$(auto "$C2")" "below the controller, in the order added"
hasnt "$(cat "$FAKE_REX_DIR/log")" "--focus=true" "no focus"
eq "$(grep -cE ' focus |move .*--focus' "$FAKE_REX_DIR/log")" 0 "focus is never touched"

# A group reordered by hand is put back by the next command.
set_order "$S2" "$X" "$C1" "$C2" "$A" "$S1"
spawned db; S3=$S
eq "$(tabs_are)" "other|◆ Controller · planner|↳ api|↳ web|↳ sh|↳ db|$(auto "$C2")" "group restored"

# ---- release puts names back ---------------------------------------------

run release web; eq $RC 0 "release"
eq "$(label "$S2")" web "spawned tab gets its name back"
eq "$(label "$C1")" "◆ Controller · planner" "mark stays while workers remain"
eq "$(tabs_are)" "other|◆ Controller · planner|↳ api|↳ sh|↳ db|web|$(auto "$C2")" "released tab leaves the group"
run release sh; eq "$(label "$A")" "my shell" "adopted tab gets its name back"
run release db --close; eq $RC 0 "release --close"
run release api
eq "$(label "$C1")" planner "mark goes with the last worker"
eq "$(label "$S1")" api "last worker restored"
[ -e "$REX_TABS_STATE/tabs.json" ]; eq $? 1 "nothing left to remember"

# ---- automatic names -------------------------------------------------------

setup; name_tab "$C1" ""; rm "$FAKE_REX_DIR/windows/$(wid "$C1")/label"
set_cwd "$C1" "/srv/work/photo site"
add_block "$A"
run adopt "$A" --name sh
eq "$(label "$C1")" "◆ Controller · photo site" "directory as the short name"
set_cwd "$C1" /srv/elsewhere
spawned api
eq "$(label "$C1")" "◆ Controller · photo site" "short name is kept"
run release api; run release sh
eq "$(label "$C1")" "$(auto "$C1")" "back to automatic"
[ -e "$FAKE_REX_DIR/windows/$(wid "$C1")/label" ]; eq $? 1 "custom name cleared, not typed"
eq "$(label "$A")" "$(auto "$A")" "adopted tab back to automatic"

setup; rm "$FAKE_REX_DIR/windows/$(wid "$C1")/label"; set_cwd "$C1" /srv/me
spawned api; eq "$(label "$C1")" "◆ Controller" "home directory is not used"
setup; name_tab "$C1" Controller
spawned api; eq "$(label "$C1")" "◆ Controller" "no doubled word"
run release api; eq "$(label "$C1")" Controller "restored"
setup; name_tab "$C1" "-n \"quoted\" \$x \\ back"
spawned api; run release api
eq "$(label "$C1")" "-n \"quoted\" \$x \\ back" "odd names survive"

# ---- the user's names win ----------------------------------------------------

setup; spawned api; S1=$S
name_tab "$C1" "my plan"; name_tab "$S1" "my worker"
: >"$FAKE_REX_DIR/log"
spawned web
eq "$(label "$C1")|$(label "$S1")" "my plan|my worker" "renamed tabs are not overwritten"
eq "$(tabs_are)" "my plan|my worker|↳ web|other|$(auto "$C2")" "renamed tabs still group"
run release api
eq "$(label "$S1")" "my worker" "release keeps the user's name"
run release web
eq "$(label "$C1")" "my plan" "last release keeps the user's name"
[ -e "$REX_TABS_STATE/tabs.json" ]; eq $? 1 "forgotten"

setup; spawned api; S1=$S
name_tab "$S1" mine; spawned web
name_tab "$S1" "↳ api"; run release api
eq "$(label "$S1")" api "renamed back to the mark: ours again"

setup; spawned api; name_tab "$C1" "◆ Controller · planner "
run release api
eq "$(label "$C1")" "◆ Controller · planner " "nearly our name is not our name"

# The user clears a marked tab: it stays automatic.
setup; spawned api; S1=$S
rm "$FAKE_REX_DIR/windows/$(wid "$S1")/label"
run release api; eq "$(label "$S1")" "$(auto "$S1")" "a cleared name stays cleared"

# ---- shared tabs ---------------------------------------------------------------

# A worker pane in its controller's own tab.
setup; add_block "$A"; join_tab "$A" "$C1"
run adopt "$A" --name pane
eq "$(label "$C1")" "◆ Controller · planner" "pane in the controller's tab"
: >"$FAKE_REX_DIR/log"
spawned api
eq "$(tabs_are)" "◆ Controller · planner|↳ api|other|$(auto "$C2")" "the shared tab does not move"
run release api; run release pane
eq "$(label "$C1")" planner "restored"

# Several workers in one tab, and an adopted pane beside unowned ones.
setup; add_block "$A"; add_block "$B"; add_block "$W1"; name_tab "$A" pair
join_tab "$B" "$A"; join_tab "$W1" "$A"
run adopt "$B" --name two
eq "$(label "$A")" "↳ two" "a pane marks its tab"
run adopt "$A" --name one
eq "$(label "$A")" "↳ two, one" "several workers, in the order added"
run release two; eq "$(label "$A")" "↳ one" "one leaves"
run release one; eq "$(label "$A")" pair "original name, once"

# A released pane is closed: the rest of the tab gets its name back.
setup; add_block "$A"; add_block "$B"; name_tab "$A" pair; join_tab "$B" "$A"
run adopt "$B" --name b; run release b --close
eq "$(label "$A")" pair "restored after the pane closed"

# Two controllers, one tab.
setup; add_block "$A"; add_block "$B"; join_tab "$B" "$A"; name_tab "$A" pair
run adopt "$A" --name x
run adopt "$B" --name y --controller "$C2"
eq "$(label "$A")" "↳ x, y" "two owners"
eq "$(label "$C1")|$(label "$C2")" "◆ Controller · planner|◆ Controller" "both marked"
# It sits below the controller of its first worker and does not jump about.
eq "$(tabs_are)" "◆ Controller · planner|↳ x, y|other|◆ Controller" "follows the first"
: >"$FAKE_REX_DIR/log"
run adopt "$X" --name z --controller "$C2"
eq "$(tabs_are)" "◆ Controller · planner|↳ x, y|◆ Controller|↳ z" "the second leaves it alone"
run release x
eq "$(label "$A")|$(label "$C1")" "↳ y|planner" "first owner gone"

# ---- both roles ------------------------------------------------------------------

setup; spawned mid; M=$S
spawned other1
run spawn leaf --controller "$M" -- prog; L=${OUT#*	}
eq "$(label "$M")" "↳ ◆ mid" "worker and controller"
eq "$(tabs_are)" "◆ Controller · planner|↳ ◆ mid|↳ leaf|↳ other1|other|$(auto "$C2")" "tree order"
run release leaf --controller "$M"
eq "$(label "$M")" "↳ mid" "controller role ends"
run release mid
eq "$(label "$M")" mid "restored"

# Controllers that own each other must not loop.
setup; add_block "$A"; add_block "$B"
run adopt "$A" --name a --controller "$B"; run adopt "$B" --name b --controller "$A"
eq $RC 0 "cycle"
eq "$(label "$A")|$(label "$B")" "↳ ◆ a|↳ ◆ b" "cycle marks"

# ---- another session ------------------------------------------------------------------

setup; add_block "$A"; in_session "$A" session:far; name_tab "$A" away
: >"$FAKE_REX_DIR/log"
run adopt "$A" --name far; eq $RC 0 "adopt across sessions"
eq "$(label "$A")|$(label "$C1")" "↳ far|◆ Controller · planner" "marked"
eq "$(grep -c 'window move' "$FAKE_REX_DIR/log")" 0 "not moved"
run release far; eq "$(label "$A")" away "restored across sessions"

# ---- takeover ----------------------------------------------------------------------------

setup
spawned api --controller "$C2"; S1=$S
spawned web --controller "$C2"; S2=$S
run takeover "$C2" --force; eq $RC 0 "takeover"
eq "$(label "$C1")|$(label "$C2")" "◆ Controller · planner|$(auto "$C2")" "marks move"
eq "$(tabs_are)" "◆ Controller · planner|↳ api|↳ web|other|$(auto "$C2")" "workers move"

setup; add_block "$A"; name_tab "$A" boss
spawned api --controller "$A"; close_block "$A"
run takeover "$A"; eq $RC 0 "takeover of a gone controller"
eq "$(label "$C1")" "◆ Controller · planner" "new controller marked"
eq "$(state '.tabs | length')" 2 "the closed tab is forgotten"

# A name clash exits 4 and still marks what moved.
setup; spawned api; spawned api --controller "$C2"; spawned web --controller "$C2"; S2=$S
run takeover "$C2" --force; eq $RC 4 "clash"
eq "$(label "$C2")|$(label "$S2")" "◆ Controller|↳ web" "the skipped worker stays with the old one"

# ---- closed tabs ------------------------------------------------------------------------------

setup; spawned api; S1=$S; spawned web
close_block "$S1"; run release web
eq "$(label "$C1")" "◆ Controller · planner" "a closed worker still has a record"
run release api; eq "$RC:$(label "$C1")" "0:planner" "released"

# ---- failures never reach the command -------------------------------------------------------------------

for failure in rename:1 rename:4 move:1 ls:4 ls:1; do
  setup; add_block "$A"; name_tab "$A" mine
  echo "${failure#*:}" >"$FAKE_REX_DIR/fail-${failure%:*}"
  run spawn api -- prog; eq "$RC:${OUT%	*}:$ERR" "0:api:" "spawn, $failure"; S1=${OUT#*	}
  run adopt "$A" --name sh; eq "$RC:$OUT:$ERR" "0:sh	$A:" "adopt, $failure"
  run list --json; eq "$(printf '%s' "$OUT" | jq '.workers|length')" 2 "records kept, $failure"
  run release sh; eq "$RC:$OUT:$ERR" "0::" "release, $failure"
  run takeover "$C1" --controller "$C2" --force; eq "$RC:$OUT:$ERR" "0:api	$S1:" "takeover, $failure"
  [ -d "$REX_TABS_STATE/tabs.lock" ]; eq $? 1 "lock released, $failure"
  # The next command after Rex recovers puts everything right.
  rm "$FAKE_REX_DIR/fail-${failure%:*}"
  run marks on; eq "$RC:$ERR" "0:" "repair, $failure"
  eq "$(label "$C2")|$(label "$S1")|$(label "$C1")|$(label "$A")" "◆ Controller|↳ api|planner|mine" "repaired, $failure"
done

# A restore that fails is tried again, and the original is not lost.
setup; spawned api; S1=$S
echo 1 >"$FAKE_REX_DIR/fail-rename"; run release api; eq $RC 0 "release with rename failing"
eq "$(label "$C1")" "◆ Controller · planner" "still marked"
rm "$FAKE_REX_DIR/fail-rename"; run marks clear
eq "$RC:$(label "$C1")|$(label "$S1")" "0:planner|api" "restored later"

# json output is the same with marks on and off.
setup; run spawn api --json -- prog; on=$(printf '%s' "$OUT" | jq -S 'keys')
setup; run marks off; run spawn api --json -- prog
eq "$(printf '%s' "$OUT" | jq -S 'keys')" "$on" "same json"

# A slow server costs a few seconds at most.
setup; echo 3 >"$FAKE_REX_DIR/slow"
start=$SECONDS; run spawn api -- prog; eq $RC 0 "spawn, slow rex"
[ $((SECONDS - start)) -le 12 ]; eq $? 0 "bounded"

# Another pass holds the lock: give up on the marks, not on the command.
setup; mkdir -p "$REX_TABS_STATE/tabs.lock"
run spawn api -- prog; eq "$RC:$ERR" "0:" "spawn, marks locked"
eq "$(label "$C1")" planner "not marked"
touch -t 202001010000 "$REX_TABS_STATE/tabs.lock"
spawned web
eq "$(label "$C1")" "◆ Controller · planner" "stale lock reclaimed"

# Unreadable mark state: change nothing rather than take marks for names.
setup; spawned api; echo junk >"$REX_TABS_STATE/tabs.json"
: >"$FAKE_REX_DIR/log"
run spawn web -- prog; eq $RC 0 "spawn, bad tabs.json"; eq "$(calls)" 0 "nothing touched"
run marks clear; eq $RC 1 "clear reports it"

# ---- off, on, clear ------------------------------------------------------------------------------------

setup; run marks off; eq "$RC:$OUT" "0:" "off"
: >"$FAKE_REX_DIR/log"
spawned api; S1=$S; add_block "$A"; run adopt "$A" --name sh; run release sh
run takeover "$C1" --controller "$C2" --force
eq "$(grep -cE 'window (ls|rename|move)|^--autostart=false ls ' "$FAKE_REX_DIR/log")" 0 "off: no tab calls"
eq "$(label "$C1")|$(label "$S1")" "planner|api" "off: names unchanged"

run marks on; eq $RC 0 "on"
eq "$(label "$C2")|$(label "$S1")" "◆ Controller|↳ api" "on reapplies"
eq "$(tabs_are)" "planner|other|◆ Controller|↳ api|$(auto "$A")" "on moves"
run marks off; eq "$(label "$C2")|$(label "$S1")" "$(auto "$C2")|api" "off removes"
run marks on; run marks clear; eq "$(label "$S1")" api "clear removes"
spawned web; eq "$(label "$S1")" "↳ api" "clear does not turn marks off"

echo 1 >"$FAKE_REX_DIR/fail-rename"; run marks clear; eq $RC 1 "clear with renames failing"
rm "$FAKE_REX_DIR/fail-rename"; touch "$FAKE_REX_DIR/down"
run marks clear; eq $RC 6 "clear with server down"
rm "$FAKE_REX_DIR/down"; run marks clear; eq "$RC:$(label "$S1")" "0:api" "clear after recovery"
run marks; eq $RC 2 "marks without a word"
run marks maybe; eq $RC 2 "marks with a wrong word"
REX_BLOCK="" run marks clear; eq $RC 0 "marks needs no controller"

# ---- old state, hostile names, concurrency ------------------------------------------------------------

setup; add_block "$A"; mkdir -p "$REX_TABS_STATE/workers"
jq -n --arg b "$A" --arg c "$C1" '{version:1,block_id:$b,controller:$c,name:"old",origin:"adopt"}' \
  >"$REX_TABS_STATE/workers/${A#block:}.json"
spawned api
eq "$(label "$A")|$ERR" "↳ old|" "a record with no new fields"

setup; name_tab "$C1" "$(printf 'a\033[31m\302\233b\342\200\256c')"
spawned api
eq "$(label "$C1")" "◆ Controller · a[31mbc" "control characters stripped from the mark"
eq "$(LC_ALL=C tr -d '\012\040-\176' <"$REX_TABS_STATE/tabs.json" | tr -d '◆·' | LC_ALL=C tr -d '\200-\377')" "" "stored clean"
eq "$(state '[.tabs[].original] | map(select(. != null)) | sort')" '["a[31mbc","api"]' "original stored clean"

setup
long=abcdefghijklmnopqrstuvwxyz01234
add_block "$A"; for i in 1 2 3 4 5; do
  b=block:00000000-0000-0000-0004-00000000000$i; add_block "$b"; join_tab "$b" "$A"
  run adopt "$b" --name "$long$i"
done
eq "$(label "$A" | jq -R 'length')" 128 "label capped at Rex's limit"

setup
for i in 1 2 3 4; do
  ( /bin/bash "$BIN" spawn "a$i" >/dev/null 2>&1 -- prog ) &
  ( /bin/bash "$BIN" spawn "b$i" --controller "$C2" >/dev/null 2>&1 -- prog ) &
done
wait
got=$(tabs_are)
eq "$(printf '%s' "$got" | tr '|' '\n' | grep -c '^↳ [ab][1-4]$')" 8 "parallel: all marked"
has "$got" "◆ Controller · planner|↳ a" "parallel: first group"
has "$got" "◆ Controller|↳ b" "parallel: second group"
groups=$(printf '%s' "$got" | tr '|' '\n' | awk '/^↳ / { print substr($2, 1, 1); next } { print "-" }' | uniq | tr -d '\n')
[ "$groups" = -a-b ] || [ "$groups" = -b-a ] || [ "$groups" = -a-b- ] || [ "$groups" = -b-a- ]
eq $? 0 "parallel: groups are contiguous ($groups)"
eq "$(state '[(.order|length), (.tabs|length)]')" '[8,10]' "parallel: state"
[ -d "$REX_TABS_STATE/tabs.lock" ]; eq $? 1 "parallel: no lock left"

finish
