#!/bin/bash
. "$(dirname "$0")/helpers.sh"

# help, version, usage errors
run help; eq $RC 0 "help"; has "$OUT" "spawn NAME" "help text"
run version; eq $RC 0 "version"
run bogus; eq $RC 2 "unknown command"; has "$ERR" "rex-tabs: " "error prefix"
REX_BLOCK="" run list; eq $RC 2 "no controller"
REX_BLOCK="" run list --controller "$C1"; eq $RC 0 "--controller"
REX_TABS_REX="$T/no-such-rex" run list; eq $RC 7 "missing rex"
run spawn 'bad name' -- true; eq $RC 2 "bad name"
run spawn .. -- true; eq $RC 2 "dot-dot name"
run spawn -- true; eq $RC 2 "no name"
run spawn api; eq $RC 2 "no command"

# spawn
run spawn api --cwd "$T" -- prog 'two words' '"q"; $x' --controller --focus ''
eq $RC 0 "spawn"; B=${OUT#*	}; eq "${OUT%	*}" api "spawn prints name"
printf '%s\0' prog 'two words' '"q"; $x' --controller --focus '' >"$T/want"
cmp -s "$T/want" "$(dir_of "$B")/argv"; eq $? 0 "argv unchanged"
eq "$(cat "$(dir_of "$B")/focus")" false "no focus by default"
REC="$REX_TABS_STATE/workers/${B#block:}.json"
eq "$(jq -c '[.version,.controller,.name,.origin,.expect_status,(.command|length)]' "$REC")" "[1,\"$C1\",\"api\",\"spawn\",false,6]" "record"
eq "$(cat "$REX_TABS_STATE/names/${C1#block:}/api")" "$B" "name file"
eq "$(ls -ld "$REX_TABS_STATE" | cut -c1-10)" drwx------ "state mode"
has "$(cat "$FAKE_REX_DIR/log")" "--keep-open" "keep-open"
run spawn api -- prog; eq $RC 4 "duplicate name"
run spawn json --json --expect-status --focus -- prog; eq $RC 0 "spawn --json"
eq "$(printf '%s' "$OUT" | jq -r .expect_status)" true "expect_status"

# failed spawn undoes the claim
touch "$FAKE_REX_DIR/down"; run spawn later -- prog; eq $RC 6 "spawn with server down"
rm "$FAKE_REX_DIR/down"; run spawn later -- prog; eq $RC 0 "claim was undone"

# state survives a new process; list
run list --json; eq $RC 0 "list --json"
eq "$(printf '%s' "$OUT" | jq -r '[.workers[].name]|join(",")')" api,json,later "sorted by name"
eq "$(printf '%s' "$OUT" | jq -r '.workers[0]|[.state,.session_id,.window_id,.process,.title,.exit_code]|@csv')" \
  '"none","session:s1","window:w-1","fake","api",' "worker fields"
set_status "$B" blocked "Run it?
$(printf '\033[31m')$(printf 'x%.0s' $(seq 80))" "" permission
run list; eq $RC 0 "list"; has "$OUT" "NAME" "header"; has "$OUT" "permission" "kind column"
eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 4 "one line per worker"
hasnt "$OUT" "$(printf '\033')" "no escape in list"
hasnt "$OUT" "$(printf 'x%.0s' $(seq 60))" "message cut"
run list api --json; eq "$(printf '%s' "$OUT" | jq '.workers|length')" 1 "list TARGET"
set_exit "$B" 3; run list "$B" --json
eq "$(printf '%s' "$OUT" | jq -c '.workers[0]|[.state,.exit_code]')" '["exited",3]' "exited"
touch "$FAKE_REX_DIR/down"; run list --json; eq $RC 6 "server down"; hasnt "$OUT" closed "never closed when down"
rm "$FAKE_REX_DIR/down"
close_block "$B"; run list api --json
eq "$(printf '%s' "$OUT" | jq -c '.workers[0]|[.state,.session_id]')" '["closed",null]' "closed"

# a block in another session is not reported closed
reset
add_block "$W1"; echo "session:other" >"$(dir_of "$W1")/session"
run adopt "$W1" --name far; eq $RC 0 "adopt in another session"
run list --json; eq "$(printf '%s' "$OUT" | jq -r '.workers[0].state')" none "other session is open"

# worst status wins
echo '{"records":[{"state":"done","updated_at":"b"},{"state":"error","updated_at":"a","msg":"bad"},{"state":"working","updated_at":"c"}]}' \
  >"$(dir_of "$W1")/status.json"
run list --json; eq "$(printf '%s' "$OUT" | jq -r '.workers[0]|.state+" "+.msg')" "error bad" "worst wins"

# adopt rules
reset
add_block "$W1"
run adopt block:00000000-dead --name x; eq $RC 3 "adopt missing block"
run adopt "$C1" --name x; eq $RC 4 "adopt self"
run adopt "$W1" --name one; eq $RC 0 "adopt"; eq "$OUT" "one	$W1" "adopt output"
run adopt "$W1" --name two; eq $RC 4 "already owned"
run adopt "$W1" --name two --controller "$C2"; eq $RC 4 "owned by another"
eq "$(jq -c '[.origin,.command,.cwd,.expect_status]' "$REX_TABS_STATE/workers/${W1#block:}.json")" '["adopt",null,null,false]' "adopt record"

# two controllers are isolated
add_block "$W2"
run adopt "$W2" --name one --controller "$C2"; eq $RC 0 "same name, other controller"
run list --json; eq "$(printf '%s' "$OUT" | jq -r '[.workers[].block_id]|join(",")')" "$W1" "only own workers"
run list "$W2"; eq $RC 4 "other's block"
run output "$W2"; eq $RC 4 "other's output"
run send "$W2" -- hi; eq $RC 4 "other's send"
run release "$W2"; eq $RC 4 "other's release"
run list nobody; eq $RC 3 "unknown name"
run list --all --json; eq "$(printf '%s' "$OUT" | jq -c '[.controller,(.workers|length)]')" '[null,2]' "--all"
run controllers --json
eq "$(printf '%s' "$OUT" | jq -c 'map([.block_id,.title,.live,.workers])')" \
  "[[\"$C1\",\"a title\",true,1],[\"$C2\",\"a title\",true,1]]" "controllers"
run controllers; has "$OUT" "WORKERS" "controllers table"
REX_BLOCK="" run controllers --controller "$C1" --json; eq $RC 0 "controllers --controller"
REX_BLOCK="" run list --all --controller "$C1" --json; eq $RC 0 "list --all --controller"
eq "$(printf '%s' "$OUT" | jq '.workers|length')" 2 "--all ignores the filter"

# takeover
run takeover "$C2"; eq $RC 4 "takeover of a live controller"
run takeover "$C2" --force; eq $RC 4 "name clash"; has "$ERR" "skipped one" "clash listed"
run release one; eq $RC 0 "release"
run takeover "$C2" --force; eq $RC 0 "forced takeover"
run list --json; eq "$(printf '%s' "$OUT" | jq -r '.workers[0].block_id')" "$W2" "moved"
eq "$(ls "$REX_TABS_STATE/names/${C2#block:}")" "" "old name removed"
run takeover "$C1" --controller "$C2"; eq $RC 4 "still live"
close_block "$C1"; run takeover "$C1" --controller "$C2"; eq $RC 0 "takeover of a gone controller"
run controllers --json; eq "$(printf '%s' "$OUT" | jq -r '.[0].block_id')" "$C2" "one controller left"

# release
reset
run spawn a -- prog; B=${OUT#*	}
run release a; eq $RC 0 "release"; [ -d "$(dir_of "$B")" ]; eq $? 0 "tab left open"
run list --json; eq "$(printf '%s' "$OUT" | jq '.workers|length')" 0 "released"
run adopt "$B" --name a; eq $RC 0 "re-adopt"
run release "$B" --close; eq $RC 0 "release --close"; [ -d "$(dir_of "$B")" ]; eq $? 1 "tab closed"
run spawn a -- prog; B=${OUT#*	}; close_block "$B"
run release a --close; eq $RC 0 "release closed block"

# parallel adopt of one block: one winner
reset
add_block "$W1"
for i in 1 2 3 4 5 6; do
  ( /bin/bash "$BIN" adopt "$W1" --name "n$i" >/dev/null 2>&1; echo $? >"$T/rc.$i" ) &
done
wait
eq "$(cat "$T"/rc.* | LC_ALL=C sort | tr '\n' ' ')" "0 4 4 4 4 4 " "parallel adopt"
eq "$(ls "$REX_TABS_STATE/names/${C1#block:}" | wc -l | tr -d ' ')" 1 "losers left no names"

# parallel spawn of one name: one winner, one tab
reset; rm "$T"/rc.*
for i in 1 2 3 4 5 6; do
  ( /bin/bash "$BIN" spawn same -- prog >/dev/null 2>&1; echo $? >"$T/rc.$i" ) &
done
wait
eq "$(cat "$T"/rc.* | LC_ALL=C sort | tr '\n' ' ')" "0 4 4 4 4 4 " "parallel spawn"
eq "$(ls "$FAKE_REX_DIR/blocks" | wc -l | tr -d ' ')" 3 "one tab spawned"

# stale claims and bad records
reset
add_block "$W1"
mkdir -p "$REX_TABS_STATE/names/${C1#block:}" "$REX_TABS_STATE/workers"
echo pending >"$REX_TABS_STATE/names/${C1#block:}/old"
run adopt "$W1" --name old; eq $RC 4 "fresh pending claim holds"
touch -t 202001010000 "$REX_TABS_STATE/names/${C1#block:}/old"
run adopt "$W1" --name old; eq $RC 0 "stale claim reclaimed"
echo 'nonsense' >"$REX_TABS_STATE/workers/junk.json"
echo '{"version":2}' >"$REX_TABS_STATE/workers/future.json"
echo 'x' >"$REX_TABS_STATE/workers/.tmp.x"
run list --json; eq $RC 0 "bad records"; eq "$(printf '%s' "$OUT" | jq '.workers|length')" 1 "skipped"
has "$ERR" "skipping unreadable record" "warned"

finish
