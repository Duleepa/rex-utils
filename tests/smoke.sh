#!/bin/bash
# Live smoke test of rex-tabs against the running Rex server. Opt in by running
# it; tests/run.sh does not. It skips when there is no server.
#
# It creates one extra Rex session, puts every tab it needs in it, and ends that
# session on exit, also on failure. Your own tabs and rex-tabs state are not
# touched. Because that session is not yours, every per-block call is also a
# cross-session call, which rex only answers when it passes -s.
set -u -o pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BIN="$ROOT/bin/rex-tabs"
REX=${REX_TABS_REX:-rex}
rx() { "$REX" --autostart=false "$@" </dev/null; }

skip() { echo "smoke: skipped ($1)"; exit 0; }
command -v jq >/dev/null 2>&1 || skip "no jq"
command -v "$REX" >/dev/null 2>&1 || skip "no rex"
rx ls >/dev/null 2>&1 || skip "no Rex server"

T=$(mktemp -d "${TMPDIR:-/tmp}/rex-tabs-smoke.XXXXXX") || exit 1
export REX_TABS_STATE="$T/state"
# rex counts the session of REX_BLOCK or REX_SESSION as the caller's own, so
# neither may point into the test session. rex-tabs gets --controller instead.
unset REX_SESSION
SESSION=""
OTHER=""
cleanup() {
  if [ -n "$OTHER" ] && ! rx kill "$OTHER" >/dev/null 2>&1; then
    echo "smoke: could not end $OTHER; end it with: rex kill $OTHER" >&2
  fi
  if [ -n "$SESSION" ] && ! rx kill "$SESSION" >/dev/null 2>&1; then
    echo "smoke: could not end $SESSION; end it with: rex kill $SESSION" >&2
  fi
  rm -rf "$T"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

PASSES=0
FAILS=0
ok() { PASSES=$((PASSES + 1)); }
fail() { FAILS=$((FAILS + 1)); printf 'FAIL: %s\n' "$1" >&2; }
eq() { if [ "$1" = "$2" ]; then ok; else fail "$3: expected [$2] got [$1]"; fi; }
has() { case $1 in *"$2"*) ok ;; *) fail "$3: [$2] not in [$1]" ;; esac; }
die() { printf 'smoke: %s\n' "$1" >&2; exit 1; }

# tabs COMMAND ARGS...: rex-tabs as the test's controller (a later
# --controller in ARGS wins). run also sets OUT, ERR and RC.
tabs() { /bin/bash "$BIN" "$1" --controller "$C1" "${@:2}"; }
run() {
  OUT=$(tabs "$@" 2>"$T/err" </dev/null)
  RC=$?
  ERR=$(cat "$T/err")
}
field() { tabs list "$1" --json 2>/dev/null | jq -r ".workers[0].$2"; }
wait_state() { # TARGET STATE
  local i=0
  while [ "$(field "$1" state)" != "$2" ]; do
    i=$((i + 1))
    [ "$i" -lt 50 ] || { fail "$1 did not become $2"; return 1; }
    sleep 0.2
  done
  ok
}
wait_output() { # TARGET TEXT
  local i=0
  until [[ "$(tabs output "$1" 2>/dev/null)" == *"$2"* ]]; do
    i=$((i + 1))
    [ "$i" -lt 50 ] || { fail "$1 never printed $2"; return 1; }
    sleep 0.2
  done
  ok
}
block_gone() { rx block inspect -s "$1" "$1" >/dev/null 2>&1; [ $? -eq 3 ]; }

# A worker that reports whatever state it is told to, and exits 3 on "quit".
cat >"$T/worker.sh" <<'WORKER'
report() { printf '\033]7501;state=%s:app=smoke:%smsg=%s\033\\' "$1" "$2" "$(printf '%s' "$3" | base64 | tr -d '\n')"; }
report working '' 'starting'
echo ready
while IFS= read -r line; do
  echo "got: $line"
  case $line in
    working|done|error|idle) report "$line" '' "now $line" ;;
    blocked) report blocked 'kind=permission:' 'Run it?' ;;
    quit) exit 3 ;;
  esac
done
WORKER

# ---- setup ----------------------------------------------------------------

created=$(rx new "rex-tabs-smoke-$$" -c "$T" --json -- sleep 600) || die "cannot create a session"
SESSION=$(printf '%s' "$created" | jq -er .session_id) || die "no session ID"
C1=$(printf '%s' "$created" | jq -er '.initial_windows[0].block_ids[0]') || die "no block ID"
new_tab() { rx window new "$1" -s "$C1" -c "$T" --focus=false --json -- "${@:2}" | jq -er '.block_ids[0]'; }

# ---- spawn, list, output ----------------------------------------------------

run spawn w --cwd "$T" --expect-status -- /bin/sh "$T/worker.sh"
eq "$RC" 0 "spawn ($ERR)"
W=${OUT#*	}
eq "${OUT%	*}" w "spawn prints the name"
[ "$W" != "$OUT" ] || die "spawn failed; cannot go on"
wait_state w working
eq "$(field w session_id)" "$SESSION" "worker is in the controller's session"
eq "$(field w app),$(field w msg),$(field w origin)" "smoke,starting,spawn" "status fields"
has "$(field w window_id)" "window:" "window ID"
run list
has "$OUT" "NAME" "list header"; has "$OUT" "$W" "list row"
wait_output w ready
run output w
has "$OUT" "--- begin untrusted output: w [" "begin marker"
has "$OUT" "--- end untrusted output: w [" "end marker"
run output w --lines 1
eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 3 "--lines 1"

# ---- send and watch -----------------------------------------------------------

run watch --once
eq "$RC:$OUT" "0:" "working is quiet"
run send w -- done
eq "$RC" 0 "send ($ERR)"
wait_output w "got: done"
wait_state w done
run watch --once
eq "$OUT" "rex-tabs event=done name=w block=$W msg=\"now done\"" "watch done"
run watch --once
eq "$OUT" "" "no duplicate"
run send w -- error
wait_state w error
# Nothing was watching while that changed.
run watch --once
eq "$OUT" "rex-tabs event=error name=w block=$W msg=\"now error\"" "change between watches"

run send w -- blocked
wait_state w blocked
run watch --once
eq "$OUT" "rex-tabs event=blocked name=w block=$W kind=permission msg=\"Run it?\"" "watch blocked"
run send w -- nope
eq "$RC" 5 "send to blocked"
run send w --force -- nope
eq "$RC" 5 "send --force to blocked"
run output w
case $OUT in *nope*) fail "refused text reached the worker" ;; *) ok ;; esac

# The test's own worker, so answering its pretend prompt directly is fine.
rx send -s "$W" -b "$W" "quit" >/dev/null && rx send-key -s "$W" -b "$W" enter >/dev/null
wait_state w exited
eq "$(field w exit_code)" 3 "exit code"
run watch --once
eq "$OUT" "rex-tabs event=exited name=w block=$W exit=3" "watch exited"
run output w
has "$OUT" "got: quit" "output after exit"
run send w -- x
eq "$RC" 3 "send to exited"

run release w
eq "$RC" 0 "release"
if block_gone "$W"; then fail "release closed the tab"; else ok; fi
run adopt "$W" --name w
eq "$RC" 0 "adopt again ($ERR)"
run release w --close
eq "$RC" 0 "release --close ($ERR)"
if block_gone "$W"; then ok; else fail "release --close left the block"; fi

# ---- expected status that never comes -------------------------------------------

run spawn mute --expect-status -- sleep 300
eq "$RC" 0 "spawn mute"
run send mute -- x
eq "$RC" 5 "send with no status"
run send mute --force --no-enter -- x
eq "$RC" 0 "send --force with no status ($ERR)"
run release mute --close

# ---- a one-off shell task ---------------------------------------------------------

run spawn task --cwd "$T" --sh 'echo "a b" | tr a-z A-Z && echo "in-$((40 + 2))" && exit 3'
eq "$RC" 0 "spawn --sh ($ERR)"
K=${OUT#*	}
wait_state task exited
eq "$(field task exit_code)" 3 "shell task exit code"
wait_output task "A B"
wait_output task in-42
run list task
has "$OUT" "exit=3" "exit code in the table"
run watch --once
has "$OUT" "rex-tabs event=exited name=task block=$K exit=3" "watch shell task"
run send task -- x
eq "$RC" 3 "send to a finished shell task"
run release task --close

# A failure before the last part of a pipe or list is still seen through &&.
run spawn task2 --sh 'false && echo not-reached'
wait_state task2 exited
eq "$(field task2 exit_code)" 1 "&& stops at a failure"
run output task2
case $OUT in *not-reached*) fail "ran past a failure" ;; *) ok ;; esac
run release task2 --close

# ---- a status that outlives its program ------------------------------------------------

# A real shell: the "agent" runs in it, reports done, and quits back to it.
cat >"$T/agent.sh" <<'AGENT'
printf '\033]7501;state=done:app=smoke\033\\'
while IFS= read -r line; do
  [ "$line" != quit ] || exit 0
  echo "agent got: $line"
done
AGENT
run spawn sh1 --cwd "$T" --expect-status -- /bin/sh
eq "$RC" 0 "spawn a shell ($ERR)"
run send sh1 --force -- "/bin/sh '$T/agent.sh'"
eq "$RC" 0 "start the agent ($ERR)"
wait_state sh1 done
run send sh1 -- hello
eq "$RC" 0 "send while the agent is in front ($ERR)"
wait_output sh1 "agent got: hello"
run send sh1 -- quit
eq "$RC" 0 "tell the agent to quit ($ERR)"
sleep 1
eq "$(field sh1 state)" done "done outlives the agent"
run send sh1 -- 'echo "ran-$((70 + 7))"'
eq "$RC" 5 "stale status refused"
has "$ERR" "no longer in the foreground" "stale message"
run output sh1
case $OUT in *ran-*) fail "refused text reached the shell" ;; *) ok ;; esac
run send sh1 --force -- 'echo "ran-$((70 + 7))"'
eq "$RC" 0 "--force reaches the shell ($ERR)"
wait_output sh1 ran-77
run release sh1 --close

# ---- adopt, multi-line send, closed ----------------------------------------------

A=$(new_tab adoptee /bin/sh) || die "cannot open a tab"
run adopt "$A" --name sh
eq "$OUT" "sh	$A" "adopt ($ERR)"
run adopt "$A" --name other
eq "$RC" 4 "adopt twice"
run adopt block:00000000-0000-0000-0000-000000000000 --name gone
eq "$RC" 3 "adopt a missing block"
run send sh -- 'echo "one-$((40 + 2))"
echo "two-$((50 + 5))"'
eq "$RC" 0 "multi-line send"
wait_output sh one-42
wait_output sh two-55
printf 'echo "stdin-$((60 + 6))"\n' | tabs send sh -- - >/dev/null 2>&1
eq $? 0 "send from stdin"
wait_output sh stdin-66
rx block close -s "$A" "$A" >/dev/null 2>&1
wait_state sh closed
run watch --once
eq "$OUT" "rex-tabs event=closed name=sh block=$A" "watch closed"
run watch --once
eq "$OUT" "" "closed once"
run release sh
eq "$RC" 0 "release closed"

# ---- takeover and controllers ------------------------------------------------------

C2=$(new_tab controller2 sleep 600) || die "cannot open a tab"
run spawn t --controller "$C2" -- sleep 300
eq "$RC" 0 "spawn for a second controller ($ERR)"
run list --json
eq "$(printf '%s' "$OUT" | jq '.workers|length')" 0 "controllers are isolated"
run takeover "$C2"
eq "$RC" 4 "takeover of a live controller"
rx block close -s "$C2" "$C2" >/dev/null 2>&1
run takeover "$C2"
eq "$RC" 0 "takeover ($ERR)"
run controllers --json
eq "$(printf '%s' "$OUT" | jq -c 'map([.block_id,.live,.workers])')" "[[\"$C1\",true,1]]" "controllers"

# ---- watch loop and an unreachable server ---------------------------------------------

run watch --interval 0.5 --timeout 2
eq "$OUT" "rex-tabs event=watch-ended reason=timeout" "watch timeout"
OUT=$(REX_SERVER="unix://$T/no-server.sock" tabs list 2>/dev/null)
eq $? 6 "list with no server"
OUT=$(REX_SERVER="unix://$T/no-server.sock" tabs watch --interval 0.2 --timeout 3 2>/dev/null)
eq "$OUT" "rex-tabs event=unreachable
rex-tabs event=watch-ended reason=timeout" "watch with no server"

# ---- the board, split the way the palette action does it ----------------------------------

# Every rex command line in the Lua file that targets a block names a session.
calls=$(grep -E 'REX, "(block|split|focus|capture|send|send-key)"' "$ROOT/rex/rex_tabs.lua")
[ -n "$calls" ] || fail "no rex calls found in rex_tabs.lua"
eq "$(printf '%s\n' "$calls" | grep -v '"-s"')" "" "Lua calls without -s"
# An action may only call the API on its own session, so the focus jump has to
# go through the CLI. This checks the CLI form across sessions.
eq "$(grep -c 'session\.focus_block(' "$ROOT/rex/rex_tabs.lua")" 0 "Lua focuses through the API"
focused() { rx session inspect "$SESSION" --json | jq -r '.active_window_id as $a | .windows[] | select(.window_id == $a) | .focused_block_id'; }
J=$(new_tab jump sleep 600) || die "cannot open a tab"
eq "$(focused)" "$C1" "focus before the jump"
rx focus -s "$J" "$J" >/dev/null 2>&1
eq "$(focused)" "$J" "focus another session's block"
rx block close -s "$J" "$J" >/dev/null 2>&1

board_split() {
  rx split "$@" -b "$C1" --split=right --focus=false --json \
    --env "REX_TABS_REX=$REX" --env "REX_TABS_STATE=$REX_TABS_STATE" \
    -- "$BIN" board --controller "$C1" 2>/dev/null
}
board_split >/dev/null
eq $? 3 "split of another session's block without -s"
board=$(board_split -s "$C1" | jq -er '.block_ids[0]')
if [ -n "$board" ]; then
  i=0
  until rx capture -s "$board" -b "$board" 2>/dev/null | grep -q MESSAGE; do
    i=$((i + 1))
    [ "$i" -lt 50 ] || break
    sleep 0.2
  done
  has "$(rx capture -s "$board" -b "$board" --trim 2>/dev/null)" "rex-tabs board  $C1" "board pane"
else
  fail "board split"
fi
run release t --close

# ---- tab marks ---------------------------------------------------------------------

rx block close -s "$board" "$board" >/dev/null 2>&1
tabs_of() { rx window ls -s "$1" --json; }
win() { rx block inspect -s "$1" "$1" --json | jq -r .block.window_id; }
label() { tabs_of "$1" | jq -r --arg w "$(win "$1")" '.windows[] | select(.window_id == $w) | .label'; }
auto() { local w; w=$(win "$1"); printf 'Window %s' "${w: -8}"; }
order() { tabs_of "$C1" | jq -r '[.windows[].label] | join("|")'; }
active() { tabs_of "$C1" | jq -r .active_window_id; }
unnamed() { rx window new -s "$C1" -c "$T" --focus=false --json -- sleep 600 | jq -er '.block_ids[0]'; }
dir=${T##*/}
short="◆ Controller · $dir"
before=$(active)

eq "$(label "$C1")" "$(auto "$C1")" "every release so far left the controller automatic"
bystander=$(new_tab bystander sleep 600) || die "cannot open a tab"
run spawn m1 -- sleep 300
eq "$RC:$ERR" "0:" "spawn m1"
M1=${OUT#*	}
eq "$(label "$C1")" "$short" "controller mark, named after its directory"
eq "$(label "$M1")" "↳ m1" "worker mark"
run spawn m2 -- sleep 300
M2=${OUT#*	}
eq "$(order)" "$short|↳ m1|↳ m2|bystander" "workers below the controller, in order"
eq "$(active)" "$before" "moving tabs did not change the focused tab"

N=$(unnamed) || die "cannot open a tab"
run adopt "$N" --name plain
eq "$(label "$N")" "↳ plain" "adopted tab marked"
run release plain
eq "$(label "$N")" "$(auto "$N")" "adopted tab back to its automatic name"
rx window rename -s "$N" "$(win "$N")" "my notes" >/dev/null
run adopt "$N" --name notes
eq "$(order)" "$short|↳ m1|↳ m2|↳ notes|bystander" "adopted tab moved into place"
run release notes
eq "$(label "$N")" "my notes" "adopted tab gets its name back"

rx window rename -s "$M1" "$(win "$M1")" "mine" >/dev/null
run spawn leaf --controller "$M2" -- sleep 300
eq "$(label "$M1")" "mine" "a renamed tab is left alone"
eq "$(label "$M2")" "↳ ◆ m2" "both roles"
eq "$(order)" "$short|mine|↳ ◆ m2|↳ leaf|my notes|bystander" "nested order"
run release leaf --controller "$M2" --close
eq "$(label "$M2")" "↳ m2" "controller role ends"
run release m1
eq "$(label "$M1")" "mine" "release keeps the user's name"

# A tab with two panes, one of them a worker.
P=$(rx split -s "$N" -b "$N" --split=right --focus=false --json -- sleep 600 | jq -er '.block_ids[0]') || die "cannot split"
run adopt "$P" --name pane
eq "$(label "$N")" "↳ pane" "a pane marks its tab"
run release pane --close
eq "$(label "$N")" "my notes" "restored after the pane closed"

# A worker in another session is marked where it is.
created=$(rx new "rex-tabs-smoke-other-$$" -c "$T" --window elsewhere --json -- sleep 600) || die "cannot create a session"
OTHER=$(printf '%s' "$created" | jq -er .session_id) || die "no session ID"
F=$(printf '%s' "$created" | jq -er '.initial_windows[0].block_ids[0]') || die "no block ID"
run adopt "$F" --name far
eq "$(label "$F")" "↳ far" "marked in another session"
eq "$(tabs_of "$F" | jq '.windows | length')" 1 "not moved to the controller's session"

run marks off
eq "$RC" 0 "marks off ($ERR)"
eq "$(label "$C1")|$(label "$M2")|$(label "$F")" "$(auto "$C1")|m2|elsewhere" "off puts the names back"
run spawn m3 -- sleep 300
M3=${OUT#*	}
eq "$(label "$M3")|$(label "$C1")" "m3|$(auto "$C1")" "off: no marks"
run marks on
eq "$RC" 0 "marks on ($ERR)"
eq "$(label "$C1")|$(label "$M2")|$(label "$M3")|$(label "$F")" "$short|↳ m2|↳ m3|↳ far" "on reapplies them"
eq "$(active)" "$before" "the focused tab never changed"

run release m2 --close
run release m3 --close
run release far
eq "$(label "$C1")" "$(auto "$C1")" "last release: controller automatic again"
eq "$(label "$F")" "elsewhere" "restored across sessions"
[ -e "$REX_TABS_STATE/tabs.json" ] && [ "$(jq '.tabs | length' "$REX_TABS_STATE/tabs.json")" != 0 ]
eq $? 1 "no marked tabs left"

# The names to put back are lost: our own marks are still not taken for names.
run spawn m4 -- sleep 300
M4=${OUT#*	}
rm "$REX_TABS_STATE/tabs.json"
run spawn m5 -- sleep 300
M5=${OUT#*	}
eq "$(label "$C1")|$(label "$M4")" "$short|↳ m4" "lost tabs.json: nothing doubled"
rm "$REX_TABS_STATE/tabs.json"
run release m4
eq "$(label "$M4")" "m4" "lost tabs.json: release straight away"
run release m5 --close
# This controller's short name was only its directory; that is what comes back.
eq "$(label "$C1")" "$dir" "lost tabs.json: the short name stays as the name"
[ -e "$REX_TABS_STATE/tabs.json" ] && [ "$(jq '.tabs | length' "$REX_TABS_STATE/tabs.json")" != 0 ]
eq $? 1 "lost tabs.json: no marked tabs left"

printf 'smoke: %d passed, %d failed\n' "$PASSES" "$FAILS"
[ "$FAILS" -eq 0 ]
