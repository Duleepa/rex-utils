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

Run on 2027-01-01.

## Automated checks

| Command | Result |
|---|---|
| `/bin/bash tests/run.sh` | all 7 test files passed (uses a fake rex) |
| `/bin/bash tests/smoke.sh` | 108 passed, 0 failed, against the live server |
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
- A real Claude Code tool permission prompt or question. That these report
  `blocked` was not checked here.
- The skill driving a controller agent (README quickstart step 6).
- Claude Code started with a prompt on its command line, or quitting any way
  other than `/exit`.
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
