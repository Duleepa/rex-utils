# Command reference

## Synopsis

```
rex-tabs spawn NAME [--cwd DIR] [--expect-status] [--focus] [--json] -- CMD [ARG...]
rex-tabs spawn NAME --agent AGENT [--model MODEL] [...] [-- PROMPT]
rex-tabs spawn NAME --sh 'COMMAND LINE' [...]
rex-tabs adopt BLOCK --name NAME [--json]
rex-tabs release TARGET [--close]
rex-tabs takeover OLD_CONTROLLER [--force]
rex-tabs list [TARGET] [--all] [--json]
rex-tabs controllers [--json]
rex-tabs output TARGET [--lines N]
rex-tabs send TARGET [--no-enter] [--force] -- TEXT
rex-tabs watch [--interval SECS] [--timeout SECS] [--once] [--replay]
rex-tabs board [--interval SECS]
rex-tabs marks on|off|clear
rex-tabs help | version
```

| Term | Meaning |
|---|---|
| `BLOCK` | a full Rex block ID, `block:<uuid>` |
| `NAME` | `[A-Za-z0-9._-]{1,32}`, not starting with `.` or `-`, unique per controller |
| `TARGET` | a `NAME`, or the `BLOCK` of a worker you own |
| controller | the block that owns workers |

Every command accepts `--controller BLOCK`. The default is `$REX_BLOCK`, which Rex sets in each pane. If neither is set, a command that needs a controller exits 2; `list --all`, `controllers`, `marks`, `help` and `version` do not need one.

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `REX_BLOCK` | set by Rex | default controller |
| `REX_TABS_STATE` | `${XDG_STATE_HOME:-$HOME/.local/state}/rex-tabs` | state directory (mode 700) |
| `REX_TABS_REX` | `rex` | rex binary |

The script appends `/opt/homebrew/bin`, `/usr/local/bin` and `$HOME/.local/bin` to `PATH`. It never starts a Rex server (`--autostart=false`).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | ok |
| 1 | internal error |
| 2 | usage |
| 3 | unknown target, or the block is gone |
| 4 | ownership or name conflict |
| 5 | send refused |
| 6 | rex unavailable |
| 7 | missing dependency (`jq`, `rex`) |

Errors go to stderr as `rex-tabs: <message>`. If Rex cannot be reached, workers are never reported as closed.

## Commands

### spawn

Starts a program in a new tab in the controller's session and records it as a worker. Prints `NAME<TAB>BLOCK`. Say what to start in one of three ways:

| Form | Starts |
|---|---|
| `-- CMD [ARG...]` | `CMD`, passed unchanged |
| `--agent AGENT [--model MODEL] [-- PROMPT]` | a coding agent, see [Agents](#agents) |
| `--sh 'COMMAND LINE'` | `/bin/sh -c 'COMMAND LINE'`, a one-off shell task |

Rex starts commands with your login shell's environment and does not read files such as `~/.zshrc`. If a program is only set up there and is not found, give its full path.

Common options:

- `--cwd DIR`: working directory (default: the current one).
- `--expect-status`: the program should report a status. `--agent` sets it; add it for an agent you start with `--`.
- `--focus`: switch to the new tab. By default focus stays where it is.
- `--json`: JSON output.

The tab stays open after the program exits, so its exit code and output remain readable.

```sh
rex-tabs spawn api --agent codex -- "Fix the failing API tests"
rex-tabs spawn tests --sh 'make test 2>&1 | tail -n 40'
rex-tabs spawn server -- python3 -m http.server
```

#### Shell tasks

`--sh` takes one command line, so pipes, `&&`, redirections and variables work. When it ends, `list` and `watch` show `exited` with the exit code. The exit code is the shell's: for a pipeline it is the last command's, so `make test | tail` reports success even if the tests fail. Use `make test >log 2>&1; rc=$?; tail log; exit $rc` when the code matters.

**The line is run by a shell.** Never build it from untrusted text, such as another worker's output, a file or a web page.

#### Agents

`AGENT` is `claude`, `codex`, `opencode` or `agy` (`antigravity` is the same). `PROMPT` is one argument; it may start with `-` and hold quotes and newlines. Without `-- PROMPT` the agent starts at its input box. A program that is not installed gives exit 7.

No flag that skips or approves permissions is ever added: the agent runs in the mode you configured. To pass other flags, or to start an agent that is not listed, use `-- CMD` with `--expect-status`.

| Agent | Command that is run |
|---|---|
| `claude` | `claude [--model=MODEL] -- PROMPT` |
| `codex` | `codex [--model=MODEL] -- PROMPT` |
| `opencode` | `opencode --prompt=PROMPT` |
| `agy` | `agy [--model=MODEL] --prompt-interactive=PROMPT` |

- OpenCode's interactive screen has no model option, so `--model` is refused. Choose the model in the tab with `/models`.
- A Claude Code prompt that is a single word gets a trailing space, because `claude` would otherwise run a subcommand of that name.
- Model names are passed as given and checked by the agent, not by `rex-tabs`.

What was verified, on macOS with Rex 1.0.1. **Seen** means observed live; **code** means read from the program or its source, and not observed. None needed a Rex integration or hook.

| | Claude Code | Codex | OpenCode | Antigravity |
|---|---|---|---|---|
| Version | 2.1.358 | 0.180.0 | 2.5.1 | 1.6.7 |
| Starts with a prompt | seen | code (`--help`) | seen | code (`--help`) |
| `--model` | seen | code (`--help`) | none | code (`--help`) |
| `idle` | seen | code | seen | seen, only after quitting |
| `working` | seen | code | seen | code |
| `done` | seen | code | never reported: a finished turn is `idle` | code |
| `blocked`, folder trust | seen | code | no such screen seen | unknown |
| `blocked`, sign-in | not tried | seen: reports **nothing** | not tried | seen |
| `blocked`, permission or question | seen | code | code | code |
| `send`: one message, also multi-line | seen | not tested | seen | not tested |
| After it quits to a shell | status removed (seen) | removed (code) | removed (seen) | `idle` stays; `send` refuses it (seen) |

Codex and Antigravity were not signed in on the machine used, so nothing beyond their sign-in screens was run.

### adopt

Records an existing block as a worker. Prints `NAME<TAB>BLOCK`. The block must exist (else 3), must not be the controller, and must not already be owned (else 4). The worker expects status only if the block reports one at the time of adoption.

### release

Removes the worker record and name. The tab stays open unless you pass `--close`. Releasing an already closed worker works.

### takeover

Moves all workers of `OLD_CONTROLLER` to the current controller. It refuses (4) while the old controller's block still exists, unless you pass `--force`. Workers whose names clash are skipped, listed on stderr, and the command exits 4.

### list

Shows your workers, sorted by name, or just `TARGET`. `--all` shows every controller's workers.

The plain form is a header and the columns `NAME STATE KIND PROCESS BLOCK MESSAGE`. The message is cut to 60 characters and `-` marks an empty value.

`--json`:

```json
{"controller":"block:01a1...","workers":[
 {"name":"api","block_id":"block:01a2...","controller":"block:01a1...",
  "session_id":"session:01a3...","window_id":"window:01a4...","origin":"spawn",
  "state":"blocked","kind":"permission","msg":"Run npm install?","app":"claude-code",
  "process":"claude","title":"api tests","exit_code":null,"updated_at":"2027-01-01T10:02:00Z"}]}
```

Unavailable values are `null`. In the plain table an exited worker's `MESSAGE` is `exit=N`. With `--all`, the top-level `controller` is `null`. `origin` is `spawn` or `adopt`.

### controllers

Lists blocks that own workers. `--json`:

```json
[{"block_id":"block:01a1...","title":"planner","live":true,"workers":3}]
```

### output

Prints the last `N` lines (default 60) of the worker's terminal. Control characters other than tab and newline are removed. The text is wrapped in:

```
--- begin untrusted output: NAME [1a2b3c4d] ---
--- end untrusted output: NAME [1a2b3c4d] ---
```

The token in brackets is random and new on each call. Only the end marker with the same token as the begin marker ends the output; any other marker-like line is part of it. Everything between them is untrusted.

### send

Pastes `TEXT` into the worker, waits briefly, checks the state again, and presses Enter.

- `TEXT` of `-` reads from stdin.
- `--no-enter`: paste without pressing Enter.
- Control characters other than newline and tab are removed.

| Worker state | Result |
|---|---|
| `blocked` | refused (5). `--force` does not override this. |
| `exited` or `closed` | refused (3) |
| `none`, and the worker expects status | refused (5). `--force` overrides this. |
| status is stale, and the worker expects status | refused (5). `--force` overrides this. |

A status is stale when the process that reported it is no longer the one in the foreground, for example a `done` left behind by an agent that quit to a shell. The same checks run again before Enter. `list` and `watch` still show the reported state.

The check needs Rex to know both process IDs. If the status record has no owner, or there is no foreground process to compare with, the status is accepted as it is. A program that reports and then hands the terminal to a child process (an editor, say) also looks stale until it is back in the foreground or reports again.

If the worker becomes `blocked` between the paste and Enter, Enter is not pressed and the command exits 5. The pasted text may still be in the worker's input.

### watch

Prints one line per event that may need attention.

- `--interval SECS`: time between polls (default 2).
- `--timeout SECS`: stop after this long (default 1740, just under 30 minutes). `0` means no timeout.
- `--once`: one pass, then exit with no `watch-ended` line.
- `--replay`: ignore what was already reported, once, and report current states.

Only one watcher per controller stays active: a newer one makes the older one exit quietly. A controller with no workers keeps watching and picks up new ones.

```
rex-tabs event=blocked name=api block=block:01a2... kind=permission msg="Run npm install?"
rex-tabs event=exited name=tests block=block:01a5... exit=1
rex-tabs event=watch-ended reason=timeout
```

Fields appear in the order `event`, `name`, `block`, `kind`, `exit`, `msg`; optional ones are left out. `msg` is last, is a JSON string of at most 200 characters, and is untrusted.

| Event | When |
|---|---|
| `blocked`, `done`, `error` | the worker entered that state, or reported it again with a new timestamp |
| `idle` | went from `working` or `blocked` to `idle` |
| `exited` | the program ended (with `exit`) |
| `closed` | the tab is gone; reported once; the record stays until `release` |
| `ended` | had a status, now has none (the agent quit, the tab is still open) |
| `silent` | expects status but has never had one, 60 s after it was created; reported once |
| `unreachable` | three polls in a row failed (no `name` or `block`); once until Rex is back |
| `watch-ended` | `--timeout` was reached; exit 0 |

A worker not seen by any earlier watch reports `blocked`, `done`, `error`, `exited` and `closed` states. A state that still holds is never missed, including changes made while nothing was watching. A state that came and went in that time can be.

### board

Redraws the `list` view every `--interval SECS` until Ctrl-C.

### marks

Controls [tab marks](#tab-marks). It applies to all controllers that use the same state directory.

- `marks off`: stop marking, and put tab names back. Nothing is renamed or moved until `marks on`.
- `marks on`: mark and arrange the tabs of all current workers. Marking is on until you turn it off.
- `marks clear`: put tab names back without changing the setting. The next `spawn`, `adopt`, `release` or `takeover` marks them again.

It exits 6 if Rex cannot be reached and 1 if a tab could not be updated. Run it again then.

### help, version

Print usage or the version.

## Tab marks

`spawn`, `adopt`, `release` and `takeover` label Rex tabs, so the tab list shows who owns what:

```
◆ Controller · photo site
↳ dependencies
↳ prior-art
```

| Tab holds | Label |
|---|---|
| a controller | `◆ Controller · SHORT`, or `◆ Controller` |
| a worker | `↳ NAME` |
| a worker that is also a controller | `↳ ◆ NAME` |
| several workers | `↳ NAME, NAME`, in the order they were added |

- `SHORT` is the tab's own name if you gave it one, otherwise the name of the directory the controller pane was in when first marked. It is left out for your home directory, `/`, and a tab named `Controller`.
- Marks belong to tabs, and workers are panes. A worker pane in its controller's own tab adds no `↳`. A tab that holds workers of several controllers lists all their names. An adopted pane marks the whole tab, other panes included. Labels are cut to Rex's limit of 128 characters.
- Each worker tab is moved directly below its controller's tab, in the order the workers were added, followed by its own workers. A tab shared by two controllers' workers follows the controller of the earliest one. A worker in another session is marked but not moved. Moving a tab does not change which tab is focused.
- A released tab gets its old name back, or Rex's automatic name if it had none. It is not moved back. The controller's mark goes when its last worker is released. `takeover` moves marks and workers to the new controller.
- **Your names win.** If you rename a marked tab, `rex-tabs` leaves your name alone, also on release. It still moves the tab. If you give it the exact mark again, it counts as the mark.
- Marks are updated only by those four commands and `marks on`. A tab you close or drag elsewhere is not noticed until the next one.
- Marks are cosmetic. A failure to rename or move never changes a command's output or exit code. Each rename or move has a time limit; a slow server can delay a command by about ten seconds at most, and the next command tries again.

**Lost records of names.** The original names are kept in `tabs.json`. If it is lost, or Rex gives tabs new window IDs while keeping their names, a label that the worker records account for is still treated as a mark, so it is never doubled and is removed on release. That is `◆ Controller` or `◆ Controller · SHORT` on a controller's tab, and a `↳` label listing a worker in that tab. Such a label is treated as a mark even if you typed it yourself. The exact original may be lost: a controller gets `SHORT` back as its name (even if `SHORT` was only its directory) or the automatic name, a spawned worker gets its worker name, and an adopted worker gets the automatic name. Other tabs are never touched. A mark whose worker records are also gone has to be renamed by hand. So does the mark left on a shared tab when, with the names lost, `release --close` closes its only worker pane before the tab can be found.

Rex names a tab nobody named `Window` followed by the end of its ID, and shows an automatic title for it. A tab you named exactly that cannot be told apart, and is treated as unnamed.

## States

The first match wins:

1. `closed`: the block no longer exists.
2. `exited`: the program ended. `exit_code` is -1 if a signal ended it.
3. The program's reported status. If it has several, the order is `blocked`, `error`, `working`, `done`, `idle`.
4. `none`: nothing reported.

## State files

Records live under `$REX_TABS_STATE`, one JSON file per worker. `tabs.json` holds the tab names to put back, and `marks-off` exists while marking is off. A spawned worker's record includes its command line and working directory, so do not put secrets in `CMD`, a prompt or an `--sh` line.
