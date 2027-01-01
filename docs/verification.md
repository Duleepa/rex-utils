# Verification

What was actually run for `rex-tabs` 0.1.0, and what was not. "Seen" means the
result was observed in that run, not read from documentation.

## Versions

| Component | Version |
|---|---|
| Rex | 1.0.1 (server API revision 31) |
| macOS | 27.0.1, arm64 |
| Bash | 3.2.57 (`/bin/bash`) |
| jq | 1.7.1 |
| Claude Code | 2.1.358, model `claude-haiku-5-5` |
| Codex CLI | 0.180.0 |
| OpenCode | 2.5.1 |
| Antigravity (`agy`) | 1.6.7 |

Run on 2027-01-01.

## Automated checks

| Command | Result |
|---|---|
| `/bin/bash tests/run.sh` | all 8 test files passed (uses a fake rex) |
| `/bin/bash tests/smoke.sh` | 119 passed, 0 failed, against the live server |
| `rex config check rex/rex_tabs.lua` | 4 actions, no errors |

## Seen on the live server

`tests/smoke.sh` puts everything in extra sessions of its own (one, plus a
second for the cross-session mark check), with a temporary state directory, so
each per-block call crosses sessions.

- `spawn`, `adopt`, `list`, `output`, `send` (argument, multi-line, stdin),
  `release` with and without `--close`, `takeover` of a gone controller,
  `controllers`.
- `watch`: `done`, `error`, `blocked`, `exited` with `exit=3`, `closed`,
  `watch-ended`, `unreachable`. No line was repeated. A change made while no
  watcher ran was reported by the next one.
- Refusals: `send` to a blocked worker, also with `--force` (exit 5); to an
  exited one (3); to one that expects status and reports none (5).
- A server that cannot be reached gives exit 6, not closed workers.
- The board, split the way the palette action splits it, drew the worker table.
- The test session was ended after a passing run, a failing run and a run stopped
  with `SIGTERM`. With no server, the script reports that it skipped.

Also run by hand:

- The README quickstart, steps 1 to 4. Step 5 was run with a shell script that
  reports `blocked` in place of `claude`.
- `rex-tabs watch` under Claude Code's Monitor tool: each line arrived as a
  notification.
- Install into a temporary `HOME` with the `XDG_*` variables unset: a second
  install changed nothing; `rex config check` on the installed files found 4
  actions; `require("rex_tabs")` resolved from the temporary `init.lua`, and the
  check failed with "module rex_tabs not found" once the module was removed;
  uninstall removed the installed files and restored an existing `init.lua`
  byte for byte.
- The `rex.bind` line from [Rex UI](rex-ui.md) passes `rex config check`.

GitHub Actions: the tests pass on macOS and Ubuntu, and `shellcheck` and
`luac` pass on Ubuntu. That run, on `main`, was before tab marks were added. The Linux job
uses the fake rex.

## Tab marks

Seen on the live server, in extra sessions that were ended afterwards, with
temporary state directories:

- A tab nobody named has the label `Window` plus the last 8 characters of its
  window ID. Renaming it to the empty string, or to spaces, restores that label.
  Rex trims leading and trailing spaces, rejects control characters and rejects
  more than 128 characters.
- `rex window move` within a session, also of the active window, left the
  session's active window unchanged.
- `tests/smoke.sh`: marks and order after `spawn` and `adopt`; old and automatic
  names restored by `release`; a renamed tab left alone; a tab that is both
  worker and controller; a worker pane in a shared tab; a worker in another
  session marked and not moved; `marks off` and `on`; with `tabs.json`
  removed, marks not doubled and removed on release.
- With two other sessions open, `spawn` and `release` took about 0.1 s
  without marks and 0.2 to 0.26 s with them.

## Seen with Claude Code

One worker, spawned with `--expect-status` in a directory it already trusted, in
its default mode for this account (auto mode), with text-only prompts.

- At the input box it reported `idle`; while answering, `working`; then `done`.
- Paste plus Enter submitted a one-line message, a four-line message and a
  41-line message, each as a single message.
- After `/exit`, with the tab's shell still open, its status was gone: `list`
  showed `none`, `watch` reported `ended` and `send` was refused.

Separately, a Claude Code tab started in a directory it had not seen showed the
folder trust prompt, and `program_status` reported `state=blocked`,
`kind=permission`, `msg="trust this folder"`. This was read with `rex block call`,
not with `rex-tabs`.

## Agents and shell tasks

Seen in a throwaway session with a temporary state directory, ended afterwards.
No setting or sign-in was changed, no integration installed and no prompt on
screen answered. `rex skill status` showed no Codex hook and no hook support for
OpenCode, so the statuses below come from the agents themselves.

- A spawned tab got the login shell's `PATH`, so agents are found by name.
- **OpenCode.** With a prompt: `working`, then `idle`; never `done`. Without one:
  `idle`. The status `owner.pid` equalled the foreground pid, although a
  background service did the work. `send` of one line and of two lines each gave
  one message. Quitting with `/exit`, in a tab of its own and in a shell that
  stays open, removed its status.
- OpenCode's interactive command rejected `--model`, `-m` and `--prompt -x` with
  its usage text and accepted `--prompt=-x`. A prompt starting with `-`, with
  quotes, `$(...)` and a newline, arrived unchanged as one message.
- **Antigravity.** Not signed in: it reported `blocked`, `kind=auth`,
  `msg="Sign in required"` and `send` was refused. `owner.pid` equalled the
  foreground pid. After Ctrl-C in a shell that stays open it left `idle` behind,
  and `send` refused it as stale.
- **Codex.** Not signed in: the sign-in screen reported nothing, and `send` was
  refused for a worker that expects status.
- **`--agent`.** All four started. Codex and Antigravity stopped at sign-in with
  a model and a multi-line prompt on the command line. Claude Code took `- Reply
  with the word ok` and `mcp ` as prompts and reported `done`. `claude -- mcp`,
  run directly, started the `mcp` subcommand instead.
- **`--sh`.** Pipes and `&&` ran; `list` showed `exited` and `exit=3`.

Read, not observed:

- Codex source at tag `rust-v0.180.0`: it reports `idle`, `working`, `done`,
  `error`, and `blocked` for approvals (`permission`), questions and the folder
  trust and hooks screens, without asking the terminal first.
- The OpenCode 2.5.1 program: it reports only `blocked` (permission or
  question), `working` and `idle`, for the sessions open in it.
- The change notes inside the Antigravity 1.6.7 program: it reports `working`,
  `blocked`, `done`, `error` and `idle` after checking that the terminal
  supports it.

In a throwaway session, with `--permission-mode default`, two more workers:

- One asked to run a Bash command that needed approval: `list` showed `blocked`,
  kind `permission`. One that asked the user a question: `blocked`, kind
  `question`. `send` refused both (exit 5), also with `--force`, and the command
  waiting for approval did not run. Neither prompt was answered.

## Seen about Rex

- A per-block CLI call without `-s` does not find a block in another session
  (exit 3). This includes `rex split -b`.
- An action or script may only call the API on its own session:
  `rex.session.focus_block` for another one fails with a 409 "stream is not
  attached" error. `rex focus -s BLOCK BLOCK` works, also from `rex.exec`.
  This was seen with scratch scripts run by `rex do`, not with the palette.
- `rex.exec` adds its `env` to the inherited environment.
- A `done` status stays after the program that reported it has handed over to a
  shell. For a worker that expects status, `send` refuses it because the
  reporting process is no longer in the foreground; `tests/smoke.sh` checks this
  with a real shell. See [Security](security.md).
- In 8 live Claude Code tabs, reporting `working` or `done`, the status record's
  `owner.pid` equalled `process`'s `foreground.pid`.

## Not tested

- The four palette actions themselves: their prompts, pickers, error display,
  and `session.select` switching the app to another session.
- `rex config reload`, and loading the module into the running server.
- A tool permission prompt or question from Codex, OpenCode or Antigravity.
  That these report `blocked` was not seen.
- Codex and Antigravity signed in: their `working`, `done` and permission states,
  `send` to them, and that their prompt is submitted.
- The skill driving a controller agent (README quickstart step 6).
- Claude Code quitting any way other than `/exit`.
- A prompt appearing between paste and Enter on a live agent (fake rex only).
- `takeover --force`, `spawn --focus` and the `--json` forms of `spawn` and
  `adopt` on the live server (fake rex only).
- Whether typing in a worker's tab clears its `done` status in the app.
- The `idle` and `silent` watch events on the live server (fake rex only).
- A Rex server restart, and whether block IDs survive it.
- Many workers at once.
- A real Rex server on Linux.
- Tab marks as the app draws them, and that the app shows its automatic title
  again once a name is cleared. Only labels were read, with the CLI.
- `takeover` of marked tabs, nested ordering with more than two levels and
  failing or slow renames on the live server (fake rex only).
- Whether window IDs, and so tab marks, survive a Rex server restart.
- Recovery of marks after window IDs change (fake rex only; no server restart
  was tried).
- `shellcheck` on the tab mark changes (not installed here).
- `uninstall.sh` removing real marks (its test uses a stand-in command).

## Manual checklist

These change your Rex config or put prompts on your screen.

- [ ] `./install.sh`, then add `require("rex_tabs")` or use `--init-lua`.
- [ ] `rex config check`, then `rex config reload`.
- [ ] Work through the [palette checklist](rex-ui.md#manual-checklist), including
      a jump to a worker in another session.
- [ ] In a new Claude Code session, ask it to spawn a worker and watch it.
- [ ] Let a worker reach a permission prompt. Check that `rex-tabs list` shows
      `blocked` and that `rex-tabs send` refuses. Answer it yourself.
- [ ] Do the same for the folder trust prompt in a directory Claude Code has not
      seen.
