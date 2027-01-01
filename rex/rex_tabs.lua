-- Command palette actions for rex-tabs. The installer fills in the two paths
-- below. Load this file from init.lua with require("rex_tabs").
-- See docs/rex-ui.md for what these actions can and cannot do.

local REX_TABS = "@@REX_TABS@@"
local REX = "@@REX@@"

-- End the action with a message for whoever ran it. Cancelling a prompt is the
-- only way an action stops without doing its job and without calling this.
local function fail(message)
  rex.log("warn", "rex-tabs: " .. message)
  error("rex-tabs: " .. message, 0)
end

-- Run a program without a shell and return its result.
local function run(argv)
  local result, err = rex.exec(argv, { env = { REX_TABS_REX = REX }, timeout = 8 })
  if not result then
    fail("cannot run " .. argv[1] .. ": " .. tostring(err))
  end
  if result.timed_out then
    fail(argv[1] .. " timed out")
  end
  return result
end

local function failure(result)
  local text = (result.stderr or ""):gsub("%s+$", ""):gsub("^rex%-tabs: ", "")
  if text == "" then
    text = "exit " .. tostring(result.code)
  end
  return text
end

-- Run rex-tabs. The focused block is passed as --controller because the server
-- has no REX_BLOCK of its own; commands that take a controller get theirs.
local function tabs(ctx, controller, ...)
  local argv = { REX_TABS, ... }
  argv[#argv + 1] = "--controller"
  argv[#argv + 1] = controller or ctx.block_id
  local result = run(argv)
  if not result.ok then
    fail(failure(result))
  end
  return result
end

local function tabs_json(ctx, controller, ...)
  local result = tabs(ctx, controller, ...)
  local data, err = rex.json.decode(result.stdout)
  if type(data) ~= "table" then
    fail("unreadable output from rex-tabs: " .. tostring(err))
  end
  return data
end

local function need_block(ctx)
  if not ctx.block_id then
    fail("no focused block")
  end
end

-- One line of plain text for a picker row; nil when there is nothing to show.
local function line(text)
  if type(text) ~= "string" then
    return nil
  end
  text = text:gsub("%c+", " ")
  if text == "" then
    return nil
  end
  return text
end

-- Returns the chosen id or typed text, or nil. Must not be called through
-- pcall: Rex cannot pause for a prompt there.
local function answered(value, reason, detail)
  if value == nil and reason ~= "cancelled" then
    fail("prompt failed: " .. tostring(detail or reason))
  end
  return value
end

local function controller_items(controllers)
  local items = {}
  for _, c in ipairs(controllers) do
    local workers = tonumber(c.workers) or 0
    items[#items + 1] = {
      id = c.block_id,
      title = line(c.title) or c.block_id,
      subtitle = c.block_id,
      detail = workers .. (workers == 1 and " worker" or " workers") .. (c.live and "" or ", closed"),
      icon = "terminal",
    }
  end
  return items
end

local function api(method, args)
  local result, err = rex.call(method, args)
  if result == nil then
    fail(method .. " failed: " .. tostring(type(err) == "table" and err.message or err))
  end
  return result
end

-- A value from a terminal's block method, or nil if the pane cannot answer,
-- for example because it has just closed.
local function terminal(session_id, block_id, method)
  return (rex.call("block.method",
    { session_id = session_id, block_id = block_id, method = method }))
end

-- Picker rows for the terminal panes in this session whose program is still
-- running, leaving out the ids in skip.
local function pane_items(ctx, skip)
  local view = api("session.view", { session_id = ctx.session_id })
  local items = {}
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        local id = block.block_id
        if block.creator_name == "com.superlogical.terminal" and not skip[id] then
          local process = terminal(ctx.session_id, id, "process")
          if process and (process.child or not process.last_exit) then
            local title = terminal(ctx.session_id, id, "title")
            items[#items + 1] = {
              id = id,
              title = line(title and title.title) or line(window.label) or id,
              subtitle = id,
              detail = "no workers yet",
              icon = "terminal",
            }
          end
        end
      end
    end
  end
  return items
end

-- The controller that owns the focused block, or nil if it is not a worker.
local function owner_of(ctx)
  local all = tabs_json(ctx, nil, "list", "--all", "--json")
  for _, w in ipairs(all.workers or {}) do
    if w.block_id == ctx.block_id then
      return w.controller
    end
  end
  return nil
end

-- The focused block if it has workers, else its controller, else the only
-- controller, else the one the user picks.
local function choose_controller(ctx)
  local data = tabs_json(ctx, nil, "controllers", "--json")
  local controllers = {}
  for _, c in ipairs(data) do
    if (tonumber(c.workers) or 0) > 0 then
      if c.block_id == ctx.block_id then
        return c.block_id
      end
      controllers[#controllers + 1] = c
    end
  end
  if #controllers == 0 then
    fail("no controller has any workers")
  end
  local owner = owner_of(ctx)
  if owner then
    return owner
  end
  if #controllers == 1 then
    return controllers[1].block_id
  end
  return answered(rex.ui.pick({
    title = "Choose a controller",
    items = controller_items(controllers),
  }))
end

-- Focus a block wherever it is now. The block is looked up again because it may
-- have moved or closed since it was listed.
local function focus(ctx, block_id)
  local result = run({ REX, "block", "inspect", "-s", block_id, block_id, "--json", "--autostart=false" })
  if result.code == 3 then
    fail(block_id .. " is closed")
  end
  if not result.ok then
    fail("rex is unavailable: " .. failure(result))
  end
  local data = rex.json.decode(result.stdout)
  local session_id = data and data.session_id
  local window_id = data and data.block and data.block.window_id
  if not session_id or not window_id then
    fail(block_id .. " is not in a tab")
  end
  -- Not rex.session.focus_block: an action may only call the API on its own
  -- session, and the block is often in another one.
  local focused = run({ REX, "focus", "-s", block_id, block_id, "--autostart=false" })
  if not focused.ok then
    fail("cannot focus " .. block_id .. ": " .. failure(focused))
  end
  if session_id ~= ctx.session_id then
    local queued, why = pcall(rex.client.queue, "session.select",
      { session_id = session_id, window_id = window_id })
    if not queued then
      fail("cannot switch the app to the other session: " .. tostring(why))
    end
  end
end

rex.action({
  name = "rex_tabs_jump",
  title = "Tabs: Jump to Worker…",
  category = "Tabs",
  run = function(ctx)
    need_block(ctx)
    local controller = choose_controller(ctx)
    if not controller then
      return
    end
    local data = tabs_json(ctx, controller, "list", "--json")
    local items, closed = {}, {}
    for _, w in ipairs(data.workers or {}) do
      closed[w.block_id] = w.state == "closed"
      items[#items + 1] = {
        id = w.block_id,
        title = line(w.name) or w.block_id,
        detail = line(w.state),
        subtitle = line(w.msg),
        icon = "terminal",
      }
    end
    if #items == 0 then
      fail("this controller has no workers")
    end
    local choice = answered(rex.ui.pick({ title = "Jump to worker", items = items }))
    if not choice then
      return
    end
    if closed[choice] then
      fail("that worker's tab is closed")
    end
    focus(ctx, choice)
  end,
})

rex.action({
  name = "rex_tabs_controller",
  title = "Tabs: Jump to Controller",
  category = "Tabs",
  run = function(ctx)
    need_block(ctx)
    local owner = owner_of(ctx)
    if not owner then
      fail("this tab is not a worker")
    end
    focus(ctx, owner)
  end,
})

rex.action({
  name = "rex_tabs_adopt",
  title = "Tabs: Adopt This Tab…",
  category = "Tabs",
  run = function(ctx)
    need_block(ctx)
    local data = tabs_json(ctx, nil, "controllers", "--json")
    local controllers, skip = {}, { [ctx.block_id] = true }
    for _, c in ipairs(data) do
      if c.live and c.block_id ~= ctx.block_id then
        controllers[#controllers + 1] = c
        skip[c.block_id] = true
      end
    end
    local items = controller_items(controllers)
    for _, item in ipairs(pane_items(ctx, skip)) do
      items[#items + 1] = item
    end
    if #items == 0 then
      fail("no other pane to adopt into; open the controller pane in this session")
    end
    local controller = answered(rex.ui.pick({
      title = "Adopt into which controller?",
      items = items,
    }))
    if not controller then
      return
    end
    local name = answered(rex.ui.input({
      title = "Worker name",
      placeholder = "1-32 letters, digits, . _ -",
      confirm = "Adopt",
    }))
    if not name then
      return
    end
    if name == "" then
      fail("no name given")
    end
    tabs(ctx, controller, "adopt", ctx.block_id, "--name", name)
  end,
})

rex.action({
  name = "rex_tabs_board",
  title = "Tabs: Open Board",
  category = "Tabs",
  run = function(ctx)
    need_block(ctx)
    local controller = choose_controller(ctx)
    if not controller then
      return
    end
    local result = run({
      REX, "split", "-s", ctx.block_id, "-b", ctx.block_id, "--split=right", "--autostart=false",
      "--env", "REX_TABS_REX=" .. REX,
      "--", REX_TABS, "board", "--controller", controller,
    })
    if not result.ok then
      fail("cannot open the board: " .. failure(result))
    end
  end,
})
