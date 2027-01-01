# Using rex-tabs with Claude Code

Run Claude Code in one Rex tab and make it the controller. It starts or adopts workers, watches them, and tells you which need you.

## Setup

`./install.sh` copies the skill to `~/.claude/skills/rex-tabs/SKILL.md`. Start a new Claude Code session in a Rex tab so it is picked up.

## What to ask

- "Spawn a worker called api to fix the failing API tests."
- "What are my tabs doing?"
- "Watch the workers and tell me when one is blocked or done."
- "What did the api worker change?"
- "Tell the api worker to also update the changelog."

## How watching works

The skill has Claude run `rex-tabs watch` with the Monitor tool, with a 30 minute timeout. Each event line reaches the controller as a notification. The watcher ends itself after 29 minutes with `event=watch-ended`; Claude starts it again and runs `rex-tabs list` to catch anything in between.

## Permission prompts

Claude will not answer a worker's permission prompt or question. It tells you which tab and what is asked, and you answer there. `rex-tabs send` also refuses while a worker is `blocked`.

Claude Code's folder trust prompt, shown the first time it runs in a directory, has been observed reporting `state=blocked` with `kind=permission`. We have not checked that every Claude Code dialog reports a status. For that reason, spawn agents with `--expect-status`: `send` then also refuses while the worker reports nothing.

Workers run with whatever permission mode your Claude Code settings give them. `rex-tabs` adds no flags, and the skill tells Claude not to loosen permissions unless you ask for it by name.

## Permission settings

You may want to let the controller read status without prompting. For example, in `~/.claude/settings.json`, merged with what you already have:

```json
{
  "permissions": {
    "allow": [
      "Bash(rex-tabs list:*)",
      "Bash(rex-tabs controllers:*)",
      "Bash(rex-tabs watch:*)"
    ],
    "ask": [
      "Bash(rex-tabs send:*)",
      "Bash(rex send:*)",
      "Bash(rex send-key:*)",
      "Bash(rex api call:*)"
    ]
  }
}
```

Do not allow the commands in the `ask` list, or broader patterns that cover them such as `Bash(rex:*)` or `Bash(rex-tabs:*)`. See [Security](security.md).

## Other agents

Only the skill is specific to Claude Code. The [command line tool](cli.md) works with any program, and any agent that can run shell commands can act as a controller if you give it the same rules.
