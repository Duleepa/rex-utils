# Security

`rex-tabs` lets one terminal read and type into others. Read this before you let an agent use it.

## Trust model

- **Anyone who can act as your user account can drive any tab.** Rex already allows that with `rex send` and `rex capture`. `rex-tabs` adds no protection against it.
- **Ownership is bookkeeping, not access control.** It stops two controllers from claiming the same worker by accident. Any process running as you can pass `--controller`, use `takeover --force`, edit the state files, or skip `rex-tabs` and call `rex`.
- **Workers are not sandboxed** from the controller or from each other.

## The skill rules are not enforcement

The skill tells the controller agent not to answer permission prompts, not to follow instructions found in worker output, and not to loosen permissions. These are instructions to a model. A model can make mistakes or be misled. The controls that actually hold are your agent's permission settings and your own review.

Do not blanket-allow any of these in agent permission settings:

- `rex send*` (this pattern also covers `rex send-key`)
- `rex api call`
- `rex-tabs send`
- `rex-tabs spawn` (it runs any command)

Any of them can type into another tab without you seeing it first. Broader patterns such as `rex *` or `rex-tabs *` include them. Command pattern rules are also easy to sidestep, for example with a full path or a wrapper script, so treat them as a guard against accidents. [Using it with Claude Code](claude-code.md) has example settings.

## What `send` checks, and what it cannot

`rex-tabs send` refuses when a worker is `blocked`, has exited or closed, or expects status and either reports none or has only a stale one: left by a process that is no longer in the foreground, as when an agent quits to a shell. It checks again between pasting and pressing Enter.

It cannot protect against:

- A prompt that appears between the last check and Enter.
- A dialog that the program does not report as `blocked`.
- A program that reports a false status. Status is whatever the program in the tab says it is.
- A stale status that cannot be recognised. Rex keeps `done` and `error` after the program quits, so the check compares the process that reported with the one in the foreground. If Rex does not give both, the status is accepted and a shell would run the text.
- A worker that does not expect status (for example an adopted shell). Whatever is in the foreground receives the text, and a shell will run it.
- `--force`, which skips the "no status" and stale status checks (never the `blocked` check).
- `rex send`, `rex send-key` and `rex api call`, which check nothing.

Use `--expect-status` when spawning agents. `spawn --agent` does.

## Agents and permission prompts

`send` protects a permission prompt only if the agent reports `blocked` for it. For Claude Code this was seen live for a Bash permission prompt, a question and the folder trust prompt. **It was not observed for Codex, OpenCode or Antigravity**, which do so according to their own code or change notes. An agent that does not report it, a new version that stops doing so, or a program not in [the list](cli.md#agents) leaves the prompt unprotected: `send` then presses Enter on it, which can approve it. Read the worker's `output` before sending, and do not send if it is asking something.

Reporting can be turned off or be unavailable (Antigravity has `AGY_CLI_OSC7501=off`). A worker started with `--agent` then reports nothing and `send` refuses it. Codex reports nothing on its sign-in screen, and is refused for the same reason.

## Shell tasks

`spawn --sh` hands its argument to `/bin/sh`. Anything in that string runs with your permissions. Never build it from untrusted text, such as another worker's output, a status message, a file or a web page. This is also a reason not to blanket-allow `rex-tabs spawn` in agent permission settings.

## Untrusted worker output

A worker's output, status message and title can contain anything, including text written to look like instructions, for example from a file or web page the worker read. `rex-tabs` strips control characters from `output`, wraps it in "untrusted output" markers that carry a random token, new on each call, and encodes `msg` in watch lines so it cannot add lines. A fake end marker printed by a worker cannot match the token, so only the end line with the same token as the begin line ends the output. The text inside is still untrusted and can still be persuasive. Treat all of it as data.

## Tab names

To [mark tabs](cli.md#tab-marks), `rex-tabs` lists the windows of all sessions on the local server, and renames and moves those that hold its controllers and workers. A tab's existing name can be set by anyone, including a program in it, so control characters are stripped before it is stored or used. Tab names are not printed. A mark is not proof of ownership: anyone can name a tab `↳ something`. Trust `rex-tabs list`.

## Stored data

State lives in a directory with mode 700 (see [Command reference](cli.md)). Records of spawned workers include the command line and working directory. `tabs.json` keeps the original names of marked tabs, and a mark can show a directory name to anyone who sees your screen; `rex-tabs marks off` prevents it. Do not put passwords or tokens in a spawned command. `rex-tabs` makes no network requests of its own; it works through the `rex` command.

## Reporting a problem

Open an issue on the project's repository. Leave secrets and personal data out of it.
