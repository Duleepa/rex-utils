# rex-utils

Utilities for [Rex](https://www.superlogical.com/rex/docs), the terminal multiplexer from Superlogical. This is an independent project, not an official Rex or Anthropic tool.

## rex-tabs

`rex-tabs` lets one tab, the **controller**, own other tabs, the **workers**. The controller can start them, watch them, read their output, send them text, and say which one needs you.

It is useful when you run several coding agents or long jobs side by side and want one place to ask "what is everyone doing?". It starts Claude Code, Codex, OpenCode and Antigravity workers and one-off shell tasks, and works with any other program. A Claude Code skill is included.

The Rex tab list shows who is who. The controller's tab is marked `◆`, and its workers sit below it, marked `↳`:

```
◆ Controller · photo site
↳ dependencies
↳ prior-art
```

Releasing a worker puts its tab's name back, and a tab you rename yourself keeps your name. `rex-tabs marks off` turns all of this off. [Details](docs/cli.md#tab-marks).

It has three parts:

- A command line tool, `bin/rex-tabs` (Bash and jq).
- Four Rex command palette actions, under `Tabs`.
- A Claude Code skill that teaches the controller agent to use the tool.

Rex has **no documented sidebar or panel API**, so there is no sidebar. The UI is palette actions, a picker, and a board: an ordinary pane that redraws the worker list.

## Requirements

- Rex 1.0.1 or later
- `jq`
- Bash 3.2 or later
- Optional: Claude Code, for the skill
- Optional: `codex`, `opencode` or `agy`, to start those workers

It has been developed against Rex 1.0.1 on macOS. Rex on Linux has not been tried.

## Install

```sh
git clone https://github.com/Duleepa/rex-utils.git
cd rex-utils
./install.sh
```

No `sudo`. By default this installs:

| File | Destination |
|---|---|
| `bin/rex-tabs` | `~/.local/bin/rex-tabs` |
| `skills/rex-tabs/SKILL.md` | `~/.claude/skills/rex-tabs/SKILL.md` |
| `rex/rex_tabs.lua` | `~/.config/rex/rex_tabs.lua` (or under `$XDG_CONFIG_HOME`) |

Options:

| Option | Effect |
|---|---|
| `--prefix DIR` | install the command to `DIR/bin` |
| `--no-skill` | skip the Claude Code skill |
| `--no-rex-ui` | skip the palette actions |
| `--init-lua` | add `require("rex_tabs")` to your Rex `init.lua` |
| `--force` | replace files you have changed, saving a `.bak` copy first |

Without `--init-lua` (or a yes at the prompt), the installer leaves `init.lua` alone and prints the line to add. It never reloads Rex: run `rex config reload` yourself to load the actions.

Make sure `~/.local/bin` is on your `PATH`.

## Five-minute quickstart

Run these in a Rex tab. That tab becomes the controller.

1. Start a shell task, a worker that finishes on its own:

   ```sh
   rex-tabs spawn hello --sh 'echo hello && sleep 20 && exit 3'
   ```

2. See it, then read its output:

   ```sh
   rex-tabs list
   rex-tabs output hello
   ```

3. Wait for it to end. `watch` prints an `event=exited` line with `exit=3`. Press Ctrl-C to stop watching.

   ```sh
   rex-tabs watch
   ```

4. Close it:

   ```sh
   rex-tabs release hello --close
   ```

5. Start an agent. `--agent` takes `claude`, `codex`, `opencode` or `agy`, and `rex-tabs` then will not type into the tab while nothing is reported.

   ```sh
   rex-tabs spawn reader --agent claude -- "Summarize what the tests in this project cover"
   rex-tabs board
   ```

   [What was verified for each agent](docs/cli.md#agents) differs; read it before you rely on `send`.

   If the agent shows a permission or folder trust prompt, answer it yourself in that tab. While the agent reports it, the board shows `blocked` and `rex-tabs send` refuses.

6. Or let an agent be the controller: start `claude` in a Rex tab and ask "spawn a worker to run the tests and tell me when it finishes".

You can also bring an existing tab under control with `rex-tabs adopt BLOCK --name NAME`, or with the **Tabs: Adopt This Tab…** action, which can also adopt a first worker if the controller pane is in the same session.

## Uninstall

```sh
./uninstall.sh
```

This removes tab marks (with Rex running), then only installed files you have not changed, and the block it added to `init.lua`. Worker records stay unless you pass `--purge-state`. Worker tabs are not closed.

## Limits

- Tab marks use the tab's name; Rex does not let a script set a tab's icon or colour. They are updated when you spawn, adopt, release or take over, not when you close or drag a tab.
- No sidebar or panel. The picker is a snapshot taken when you open it; the board is the live view.
- Status comes from what each program reports to Rex. A program that reports nothing shows `none` until it exits.
- `watch` polls. A state that still holds is not missed, but one that came and went while nothing was watching can be.
- A permission prompt can appear between the last check and Enter during `send`. The window is small, not zero.
- Polling costs about two `rex` calls per worker every two seconds. Large numbers of workers are untested.
- The palette actions do not support a custom `REX_SERVER` or remote hosts. See [Rex UI](docs/rex-ui.md).
- The safety rules in the skill are instructions to a model, not enforcement. Read [Security](docs/security.md).

## Documentation

- [Command reference](docs/cli.md)
- [Using it with Claude Code](docs/claude-code.md)
- [Rex palette actions](docs/rex-ui.md)
- [Security](docs/security.md)
- [Rex documentation](https://www.superlogical.com/rex/docs)

## License

[MIT](LICENSE)
