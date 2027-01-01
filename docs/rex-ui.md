# rex-tabs in the Rex app

`rex/rex_tabs.lua` adds four actions to the Rex command palette, under the
category **Tabs**. They are a front end for the [`rex-tabs` CLI](cli.md).

## Set up

`./install.sh` copies the file into your Rex config directory and fills in the
paths to `rex-tabs` and `rex`. The file then has to be loaded from `init.lua`:

```lua
require("rex_tabs")
```

The installer adds that line if you pass `--init-lua` or answer yes when it
asks. Then check and load the config:

```sh
rex config check
rex config reload
```

The copy in this repository holds placeholders instead of paths. It passes
`rex config check`, but its actions only work after installation.

## Actions

No keys are bound by default.

| Palette title | Action name | What it does |
|---|---|---|
| Tabs: Jump to Worker… | `rex_tabs_jump` | Lists a controller's workers with their state and message, and focuses the one you choose. |
| Tabs: Jump to Controller | `rex_tabs_controller` | From a worker, focuses its controller. |
| Tabs: Adopt This Tab… | `rex_tabs_adopt` | Asks for a controller and a name, then makes the focused tab a worker. |
| Tabs: Open Board | `rex_tabs_board` | Splits the focused pane and runs `rex-tabs board` on the right. |

Jump to Worker and Open Board pick the controller like this: the focused pane if
it has workers; otherwise its controller if it is a worker; otherwise the only
controller there is; otherwise you choose from a list.

To bind a key, add a line to `init.lua` after the `require`. Pick any free key:

```lua
rex.bind("ctrl+shift+j", "rex_tabs_jump")
```

## Tab marks

The tab list shows roles (`◆` controller, `↳` worker); see
[Command reference](cli.md#tab-marks). The CLI does this, so adopting from the
palette marks tabs too. `rex-tabs marks off` turns it off for the actions as
well, as long as they use the same state directory. The actions cannot set a
tab's icon or colour.

## Limits

- **No sidebar or panel.** Rex documents no API for adding one, so the live view
  is the board, which is an ordinary terminal pane.
- **The picker does not refresh.** It shows the states as they were when it
  opened. Use the board to watch changes.
- **No live updates from `init.lua`.** Event handlers (`rex.on`) work only in
  scripts run with `rex do`, so these actions cannot react when a worker changes
  state. Use [`rex-tabs watch`](cli.md) for that.
- **Jumping to another session depends on the app.** The action focuses the
  worker's pane, then asks the app you used to switch sessions. If the app cannot
  do that, the pane is focused but you stay where you were.
- **Custom `REX_SERVER` and remote hosts are not supported.** The actions talk to
  the server that `rex` finds by default on the machine that runs them.
- **The server's environment applies.** If you set `REX_TABS_STATE` or
  `XDG_STATE_HOME` only in your shell, the actions look in a different state
  directory and will not see your workers.

## Choosing a controller when adopting

Adopt This Tab lists live controllers first, from any session. After them come
the other terminal panes of the current session whose program is still running,
marked "no workers yet", so you can adopt a first worker from the palette. The
focused pane is never listed. To use a pane in another session that has no
workers yet, run `rex-tabs adopt BLOCK --name NAME` there.

## When something goes wrong

Closing a prompt does nothing, silently. Anything else that stops an action,
such as no focused pane, no workers, a closed worker, a tab that is not a worker
or a `rex-tabs` failure, ends it with an error starting `rex-tabs:`.

- **Documented by Rex:** raising an error fails the action and reports the
  message to whoever ran it. `rex.log` has no effect in actions defined in the
  config, so do not look for these messages in a log.
- **Not tested, and not documented:** how the Rex app shows that message when
  you run the action from the palette or a key. If an action seems to do
  nothing, run it with `rex do ACTION_NAME` or run the matching `rex-tabs`
  command to see the error.

## Manual checklist

Run this after installing and reloading. It opens prompts and panes on your
screen. Start with one controller tab that has spawned a worker:

```sh
rex-tabs spawn demo -- sh
```

- [ ] The palette lists all four actions under Tabs.
- [ ] In the controller, Jump to Worker lists `demo` with a state. Choosing it
      focuses the worker.
- [ ] In the worker, Jump to Controller focuses the controller.
- [ ] Opening Jump to Worker and closing it changes nothing.
- [ ] In a tab that is neither, Jump to Worker uses the only controller.
- [ ] With a second controller that has a worker, the same tab asks which one.
- [ ] In an unowned tab, Adopt This Tab asks for a controller and a name, and
      `rex-tabs list` in that controller then shows the tab.
- [ ] With no workers anywhere, Adopt This Tab offers the other panes of the
      session, not the focused one, and adopting into one works.
- [ ] Closing either adopt prompt adopts nothing and shows no error.
- [ ] The tab list shows `◆` on the controller and `↳ demo` directly below it.
- [ ] Release a worker whose tab, and a controller whose tab, had no name: the
      app shows the automatic title again.
- [ ] Open Board splits the focused pane and the table refreshes. Ctrl-C ends it.
- [ ] Move the worker to another session, then Jump to Worker: the app switches
      to that session.
- [ ] Close the worker's tab, then choose it in Jump to Worker: focus does not
      move and an error is reported.
- [ ] Jump to Controller from a tab that is not a worker reports an error. Note
      here what the app shows.

Clean up with `rex-tabs release demo --close`, and release any tabs you adopted.
