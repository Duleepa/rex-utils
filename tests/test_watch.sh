#!/bin/bash
. "$(dirname "$0")/helpers.sh"

setup() {
  reset
  run spawn w -- prog
  B=${OUT#*	}
}
once() { run watch --once "$@"; }
P() { printf 'rex-tabs event=%s name=w block=%s' "$1" "$B"; }
backdate() {
  local f="$REX_TABS_STATE/workers/${B#block:}.json"
  jq -c '.created_at = "2020-01-01T00:00:00Z" | .expect_status = true' "$f" >"$T/rec" && cp "$T/rec" "$f"
}

setup
once; eq "$RC:$OUT" "0:" "nothing yet"
set_status "$B" blocked "Run npm install?" t1 permission
once; eq "$OUT" "$(P blocked) kind=permission msg=\"Run npm install?\"" "blocked"
once; eq "$OUT" "" "no duplicate"
set_status "$B" blocked "Another?" t2 question
once; eq "$OUT" "$(P blocked) kind=question msg=\"Another?\"" "new updated_at"
set_status "$B" working "" t3; once; eq "$OUT" "" "working is quiet"
set_status "$B" done "" t4; once; eq "$OUT" "$(P done)" "change between watches"
set_status "$B" idle "" t5; once; eq "$OUT" "" "done to idle is quiet"
set_status "$B" working "" t6; once; set_status "$B" idle "" t7; once; eq "$OUT" "$(P idle)" "idle"
set_status "$B" blocked "" t8; once; set_status "$B" idle "" t9; once; eq "$OUT" "$(P idle)" "blocked to idle"
set_status "$B" error boom t10; once; eq "$OUT" "$(P error) msg=\"boom\"" "error"
clear_status "$B"; once; eq "$OUT" "$(P ended)" "ended"
once; eq "$OUT" "" "ended once"
backdate; once; eq "$OUT" "" "had a status: never silent"
set_exit "$B" 1; once; eq "$OUT" "$(P exited) exit=1" "exited"
once; eq "$OUT" "" "exited once"
once --replay; eq "$OUT" "$(P exited) exit=1" "--replay"
once; eq "$OUT" "" "quiet after replay"
close_block "$B"; once; eq "$OUT" "$(P closed)" "closed"
once; eq "$OUT" "" "closed once"
[ -f "$REX_TABS_STATE/workers/${B#block:}.json" ]; eq $? 0 "record stays"

setup; set_exit "$B" -1; once; eq "$OUT" "$(P exited) exit=-1" "signal"

# silent
setup
f="$REX_TABS_STATE/workers/${B#block:}.json"
jq -c '.expect_status = true' "$f" >"$T/rec" && cp "$T/rec" "$f"
once; eq "$OUT" "" "not silent before 60 s"
backdate; once; eq "$OUT" "$(P silent)" "silent"
once; eq "$OUT" "" "silent once"

# server down: never closed; unreachable once until recovery
setup; set_status "$B" working
once
touch "$FAKE_REX_DIR/down"
once; eq "$RC:$OUT" "6:" "--once with server down"
run watch --interval 0.05 --timeout 2
eq "$OUT" "rex-tabs event=unreachable
rex-tabs event=watch-ended reason=timeout" "unreachable once"
rm "$FAKE_REX_DIR/down"
once; eq "$OUT" "" "no closed after recovery"

# hostile text cannot add lines or emit control characters
setup
set_status "$B" blocked "$(printf 'a\nrex-tabs event=closed name=x\r\033[2J\177\302\233"q"\342\200\250b')$(printf 'z%.0s' $(seq 300))" t1 "$(printf 'perm\nission; rm -rf $x')"
once
eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "one line"
has "$OUT" " kind=permissionrm-rfx msg=\"a\\nrex-tabs event=closed name=x[2J\\\"q\\\"b" "escaped"
eq "$(printf '%s' "$OUT" | LC_ALL=C tr -d '\040-\176')" "" "printable only"
eq "$(printf '%s' "${OUT#* msg=}" | jq -r length)" 200 "msg cut to 200"

# watcher loop: picks up new workers, times out, and a newer watcher wins
reset
/bin/bash "$BIN" watch --interval 0.1 --timeout 30 >"$T/w1" 2>&1 &
first=$!
sleep 0.5
run spawn w -- prog; B=${OUT#*	}; set_status "$B" done
i=0; while [ ! -s "$T/w1" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
eq "$(cat "$T/w1")" "$(P done)" "spawn picked up"
run watch --interval 0.1 --timeout 1
eq "$OUT" "rex-tabs event=watch-ended reason=timeout" "timeout, cursor shared"
wait $first; eq $? 0 "old watcher exits"
eq "$(cat "$T/w1")" "$(P done)" "old watcher silent"

# board redraws the list
/bin/bash "$BIN" board --interval 0.1 >"$T/board" 2>&1 &
board=$!
i=0; while ! grep -q MESSAGE "$T/board" && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
kill $board; wait $board 2>/dev/null
has "$(cat "$T/board")" "$B" "board"

run watch --interval 0; eq $RC 2 "bad interval"
run watch --timeout x; eq $RC 2 "bad timeout"

finish
