-- Startup FileType replay synthesizes this context without an autocmd ID/group.
---@class divine.ReplayContext
---@field id? integer
---@field group? integer
---@field event string
---@field match string
---@field buf integer
---@field file? string
---@field data? any Event payload is supplied by Neovim or the caller.

---@alias divine.EventContext divine.ReplayContext|vim.api.keyset.create_autocmd.callback_args

local M = {}

---@class divine.EventReplay
---@field event string
---@field excluded? table<integer, boolean> Nil means dispatch every group.

---@param event string
---@return divine.EventReplay[]
local function snapshot(event)
  local events = { event }
  if event == "BufReadPost" then events = { "BufReadPre", event } end
  if event == "FileType" then events = { "BufReadPre", "BufReadPost", event } end

  ---@type divine.EventReplay[]
  local result = {}
  for _, name in ipairs(events) do
    ---@type divine.EventReplay
    local entry = { event = name }
    if name ~= "FileType" then
      entry.excluded = {}
      for _, item in ipairs(vim.api.nvim_get_autocmds({ event = name })) do
        if item.group then entry.excluded[item.group] = true end
      end
    end
    result[#result + 1] = entry
  end
  return result
end

---@param entries divine.EventReplay[]
---@param args divine.EventContext
---@return nil
local function replay(entries, args)
  vim.api.nvim_buf_call(args.buf, function()
    for _, entry in ipairs(entries) do
      ---@type vim.api.keyset.exec_autocmds
      local options = { modeline = false, data = args.data }
      if entry.event == args.event then
        options.pattern = args.match
      else
        options.buffer = args.buf
      end
      if entry.excluded then
        -- Snapshot eligible groups before dispatch: handlers may mutate the list.
        local groups, seen = {}, {}
        for _, item in ipairs(vim.api.nvim_get_autocmds({ event = entry.event })) do
          if item.group and not entry.excluded[item.group] and not seen[item.group] then
            seen[item.group] = true
            groups[#groups + 1] = item.group
          end
        end
        for _, group in ipairs(groups) do
          options.group = group
          vim.api.nvim_exec_autocmds(entry.event, options)
        end
      else
        vim.api.nvim_exec_autocmds(entry.event, options)
      end
    end
  end)
end

---@class divine.EventHandlers
---@field add fun(id: divine.NodeId, triggers: divine.Triggers)
---@field activate fun()

-- Events and exact filetypes share dispatchers. Keep the two indexes distinct
-- so activation of already open buffers only considers explicit filetypes.
---@param pending divine.Pending
---@param load fun(id: divine.NodeId)
---@return divine.EventHandlers
function M.new(pending, load)
  local handlers = {}
  ---@type table<string, table<divine.NodeId, boolean>>, table<string, table<divine.NodeId, boolean>>
  local events, filetypes = {}, {}
  ---@type table<string, { handle: integer, count: integer }>
  local dispatchers = {}
  ---@type table<string, boolean>, table<divine.NodeId, boolean>
  local busy, reserved = {}, {}

  -- Both live events and open-buffer activation load the entire batch before
  -- replay. Release reservations on failure so unrelated stubs can still fire.
  ---@param event string
  ---@param matches table<divine.NodeId, boolean|integer>
  ---@param attempt fun(id: divine.NodeId)
  ---@param handoff fun(before: divine.EventReplay[])
  ---@return nil
  local function dispatch(event, matches, attempt, handoff)
    if busy[event] then return end
    local targets = {}
    for id in pairs(matches) do
      if not reserved[id] then targets[#targets + 1] = id end
    end
    if #targets == 0 then return end
    table.sort(targets)

    local before = snapshot(event)
    busy[event] = true
    for _, id in ipairs(targets) do
      reserved[id] = true
    end
    local ok, err = pcall(function()
      for _, id in ipairs(targets) do
        -- An earlier dependency or SCC peer may already have cleaned this target.
        if pending[id] then attempt(id) end
      end
    end)
    for _, id in ipairs(targets) do
      reserved[id] = nil
    end
    if ok then
      ok, err = pcall(handoff, before)
    end
    busy[event] = nil
    if not ok then error(err, 0) end
  end

  ---@param args divine.EventContext
  ---@return nil
  local function on_event(args)
    local matches = events[args.event] or {}
    if args.event == "FileType" and filetypes[args.match] then
      matches = vim.tbl_extend("force", matches, filetypes[args.match])
    end
    dispatch(args.event, matches, load, function(before) replay(before, args) end)
  end

  ---@param id divine.NodeId
  ---@param event string
  ---@param filetype? string
  ---@return nil
  local function subscribe(id, event, filetype)
    local index, name = filetype and filetypes or events, filetype or event
    local matches = index[name] or {}
    if matches[id] then return end
    matches[id] = true
    index[name] = matches

    local entry = dispatchers[event]
    if not entry then
      -- A single callback preserves fail-fast behavior. Neovim continues with
      -- other callbacks after reporting a Lua error.
      entry = {
        handle = vim.api.nvim_create_autocmd(event, { callback = on_event, nested = true }),
        count = 0,
      }
      dispatchers[event] = entry
    end
    entry.count = entry.count + 1
    table.insert(pending[id], function()
      matches[id] = nil
      if not next(matches) then index[name] = nil end
      entry.count = entry.count - 1
      if entry.count == 0 then pcall(vim.api.nvim_del_autocmd, entry.handle) end
    end)
  end

  ---@param id divine.NodeId
  ---@param triggers divine.Triggers
  ---@return nil
  function handlers.add(id, triggers)
    for _, event in ipairs(triggers.events or {}) do
      subscribe(id, event)
    end
    for _, ft in ipairs(triggers.filetypes or {}) do
      subscribe(id, "FileType", ft)
    end
  end

  ---@return nil
  function handlers.activate()
    if not next(filetypes) then return end
    ---@type table<integer, string>, table<divine.NodeId, integer>
    local buffers, matches = {}, {}
    -- Load each node in its first matching buffer. Replay every matching
    -- buffer, even if the same node handles several of them.
    for _, buffer in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buffer) then
        local ft = vim.bo[buffer].filetype
        if filetypes[ft] then
          buffers[buffer] = ft
          for id in pairs(filetypes[ft]) do
            matches[id] = matches[id] or buffer
          end
        end
      end
    end
    dispatch("FileType", matches, function(id)
      vim.api.nvim_buf_call(matches[id], function() load(id) end)
    end, function(before)
      local ordered = vim.tbl_keys(buffers)
      table.sort(ordered)
      for _, buffer in ipairs(ordered) do
        replay(before, {
          event = "FileType",
          match = buffers[buffer],
          buf = buffer,
          file = vim.api.nvim_buf_get_name(buffer),
        })
      end
    end)
  end
  return handlers
end

return M
