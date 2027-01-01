#!/bin/bash
# spawn --agent and --sh. The agents here are stand-ins: nothing real starts.
. "$(dirname "$0")/helpers.sh"

mkdir "$T/bin"
for p in claude codex opencode agy; do printf '#!/bin/sh\n' >"$T/bin/$p"; chmod +x "$T/bin/$p"; done
PATH="$T/bin:$PATH"

# started NAME: sets B from the last spawn.
started() { eq "$RC" 0 "$1 ($ERR)"; B=${OUT#*	}; }
# argv_is LABEL ARG...: the tab was started with exactly these.
argv_is() {
  local l=$1; shift
  printf '%s\0' "$@" >"$T/want"
  cmp -s "$T/want" "$(dir_of "$B")/argv"; eq $? 0 "$l: argv [$(tr '\0' '|' <"$(dir_of "$B")/argv")]"
}
field() { jq -r "$1" "$REX_TABS_STATE/workers/${B#block:}.json"; }

P='-n "two" words '\''q'\''; $(x)
second line'

# every agent: no prompt, then a hostile prompt
run spawn c0 --agent claude; started c0; argv_is "claude bare" claude
eq "$(field .expect_status)" true "agent expects status"
run spawn c1 --agent claude -- "$P"; started c1; argv_is claude claude -- "$P"
eq "$(field '.command|join(" ")')" "claude -- $P" "command recorded"
run spawn c2 --agent claude --model m1 -- "$P"; started c2; argv_is "claude model" claude --model=m1 -- "$P"
run spawn c3 --agent claude -- mcp; started c3; argv_is "claude subcommand word" claude -- "mcp "
run spawn x0 --agent codex; started x0; argv_is "codex bare" codex
run spawn x1 --agent codex --model m1 -- "$P"; started x1; argv_is codex codex --model=m1 -- "$P"
run spawn x2 --agent codex -- resume; started x2; argv_is "codex subcommand word" codex -- resume
run spawn o0 --agent opencode; started o0; argv_is "opencode bare" opencode
run spawn o1 --agent opencode -- "$P"; started o1; argv_is opencode opencode "--prompt=$P"
run spawn a0 --agent agy; started a0; argv_is "agy bare" agy
run spawn a1 --agent agy --model 'A Model (High)' -- "$P"; started a1
argv_is agy agy '--model=A Model (High)' "--prompt-interactive=$P"
run spawn a2 --agent antigravity; started a2; argv_is antigravity agy

# a model that looks like a flag stays a value
run spawn c4 --agent claude --model --dangerously-skip-permissions; started c4
argv_is "model value" claude --model=--dangerously-skip-permissions

# no command ever gets a permission flag
hasnt "$(grep -v -- '--model=--dangerously' "$FAKE_REX_DIR/log")" "dangerously" "no permission flag"
hasnt "$(cat "$FAKE_REX_DIR/log")" "--auto " "no auto flag"

# an agent worker is guarded by send until it reports
run send c0 -- hi; eq $RC 5 "no status yet"
B=$(cat "$REX_TABS_STATE/names/${C1#block:}/c0")
set_status "$B" idle; run send c0 -- hi; eq $RC 0 "send when idle ($ERR)"

# refusals leave no name and no tab
reset
no_tab() { eq "$(ls "$FAKE_REX_DIR/blocks" | wc -l | tr -d ' ')" 2 "$1: no tab"; eq "$(ls "$REX_TABS_STATE/names/${C1#block:}" 2>/dev/null)" "" "$1: no name"; }
run spawn w --agent gemini; eq $RC 2 "unknown agent"; has "$ERR" "-- CMD" "points at the raw form"; no_tab unknown
run spawn w --agent ''; eq $RC 2 "empty agent"
run spawn w --agent; eq $RC 2 "--agent without value"
run spawn w --agent claude --model; eq $RC 2 "--model without value"
run spawn w --agent claude --model ''; eq $RC 2 "empty model"
run spawn w --model m -- prog; eq $RC 2 "--model without --agent"
run spawn w --agent opencode --model a/b; eq $RC 2 "opencode model"; has "$ERR" "/models" "says how"
run spawn w --agent claude -- two words; eq $RC 2 "two prompt arguments"
run spawn w --agent claude --; eq $RC 2 "-- without a prompt"
run spawn w --agent claude -- ''; eq $RC 2 "empty prompt"
run spawn w --agent claude prompt; eq $RC 2 "prompt without --"
no_tab refusals

# not installed
rm "$T/bin/codex"
OUT=$(PATH="$T/bin:/usr/bin:/bin" HOME="$T" /bin/bash "$BIN" spawn w --agent codex 2>&1); rc=$?
if PATH="/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin" command -v codex >/dev/null 2>&1; then
  : # rex-tabs adds those directories itself; a real codex there is found.
else
  eq $rc 7 "not installed"; has "$OUT" "codex is not installed" "message"; no_tab "not installed"
fi

# --sh
LINE='echo "a b" | tr a-z A-Z && exit 3 # $HOME'
run spawn s --sh "$LINE" --cwd "$T"; started s; argv_is sh /bin/sh -c "$LINE"
eq "$(field .expect_status)" false "shell task expects no status"
run spawn s2 --sh 'true' --expect-status; started s2; eq "$(field .expect_status)" true "--expect-status kept"
reset
run spawn w --sh; eq $RC 2 "--sh without value"
run spawn w --sh ''; eq $RC 2 "empty line"
run spawn w --sh true -- prog; eq $RC 2 "--sh with CMD"
run spawn w --sh true --; eq $RC 2 "--sh with --"
run spawn w --sh true --agent claude; eq $RC 2 "--sh with --agent"
run spawn w --sh true --model m; eq $RC 2 "--sh with --model"
run spawn w --sh 'a' 'b'; eq $RC 2 "unquoted line"
no_tab "--sh refusals"

# list shows the exit code
run spawn s --sh 'exit 3'; started s
set_exit "$B" 3; run list; has "$OUT" "exited" "state"; has "$OUT" "exit=3" "exit code in the table"
run watch --once; eq "$OUT" "rex-tabs event=exited name=s block=$B exit=3" "watch exit code"

finish
