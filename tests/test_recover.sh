#!/bin/bash
# Tab marks that outlive their entry in tabs.json.
. "$(dirname "$0")/helpers.sh"
. "$(dirname "$0")/marks_helpers.sh"

# ---- lost entries --------------------------------------------------------------

lose() { rm -f "$REX_TABS_STATE/tabs.json"; }
# Give every tab a new window ID, labels kept, as a restarted server might.
renumber() {
  local b old new n=0
  for b in "$FAKE_REX_DIR"/blocks/*; do
    old=$(cat "$b/window"); n=$((n + 1)); new="window:renumbered-$n"
    echo "$new" >"$b/window"
    [ ! -d "$FAKE_REX_DIR/windows/$old" ] || mv "$FAKE_REX_DIR/windows/$old" "$FAKE_REX_DIR/windows/$new"
  done
  rm -rf "$FAKE_REX_DIR/order"
}
labels() { printf '%s|%s' "$(label "$C1")" "$(label "$S1")"; }

for loss in lose renumber; do
  setup; spawned api; S1=$S; $loss; spawned web; S2=$S
  eq "$(labels)" "◆ Controller · planner|↳ api" "$loss: marks not doubled"
  run release web; run release api
  eq "$(labels)|$(label "$S2")" "planner|api|web" "$loss: released"

  for off in off clear; do
    setup; spawned api; S1=$S; $loss; run marks $off; eq $RC 0 "$loss: marks $off"
    eq "$(labels)" "planner|api" "$loss: marks $off restores"
  done

  # Nothing runs in between: the release itself has to know its own mark.
  setup; spawned api; S1=$S; $loss; run release api
  eq "$(labels)" "planner|api" "$loss: release straight away"

  setup; spawned api --controller "$C2"; S1=$S; $loss; run takeover "$C2" --force
  eq "$(label "$C2")|$(label "$C1")" "$(auto "$C2")|◆ Controller · planner" "$loss: takeover"

  # Both roles, then release from the leaf up.
  setup; spawned mid; S1=$S; run spawn leaf --controller "$S1" -- prog; L=${OUT#*	}
  $loss; spawned web
  eq "$(labels)|$(label "$L")" "◆ Controller · planner|↳ ◆ mid|↳ leaf" "$loss: both roles kept"
  run release leaf --controller "$S1"; eq "$(label "$S1")" "↳ mid" "$loss: one role left"
  run release mid; run release web; eq "$(labels)" "planner|mid" "$loss: both roles released"
  setup; spawned mid; S1=$S; run spawn leaf --controller "$S1" -- prog; L=${OUT#*	}
  $loss; run marks clear
  eq "$(labels)|$(label "$L")" "planner|mid|leaf" "$loss: clear with both roles"
done

# A role gained after the loss: the old mark is still not a name.
setup; spawned mid; S1=$S; lose
run spawn leaf --controller "$S1" -- prog
eq "$(label "$S1")" "↳ ◆ mid" "worker becomes controller"
run release leaf --controller "$S1"; run release mid; eq "$(label "$S1")" mid "restored"

# An adopted worker's own name cannot be recovered: back to automatic.
setup; add_block "$A"; name_tab "$A" "my shell"; run adopt "$A" --name sh; lose
run release sh; eq "$(label "$A")" "$(auto "$A")" "adopted: automatic"

# A controller that had no name of its own.
setup; rm "$FAKE_REX_DIR/windows/$(wid "$C1")/label"; spawned api; S1=$S; lose
spawned web; eq "$(label "$C1")" "◆ Controller" "bare mark kept"
run release web; run release api; eq "$(label "$C1")" "$(auto "$C1")" "bare mark removed"

# Names that only look like marks.
setup; name_tab "$X" "↳ api"; name_tab "$C2" "◆ Controller · mine"
spawned api; S1=$S; lose; spawned web
run marks clear
eq "$(label "$X")|$(label "$C2")" "↳ api|◆ Controller · mine" "bystanders untouched"
for own in "↳ something" "↳ sh, my notes" "◆ Controller · mine"; do
  setup; add_block "$A"; name_tab "$A" "$own"
  run adopt "$A" --name sh; run release sh
  eq "$(label "$A")" "$own" "a worker tab named $own is the user's"
done

finish
