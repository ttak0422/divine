---@alias divine.KeyMode 'n'|'x'|'s'|'i'|'t'|'o'
---@alias divine.Cleanup fun(id: divine.NodeId)
---@alias divine.Activate fun()

---@class divine.KeyTrigger
---@field lhs string Nonempty key sequence; expanded after startup configuration.
---@field mode? divine.KeyMode Defaults to normal mode.

---@class divine.Triggers
---@field events? string[] Canonical native Neovim event names from the compiler.
---@field commands? string[] Full user-command names.
---@field filetypes? string[] Exact filetype names.
---@field keys? divine.KeyTrigger[]
---@field modules? string[] Exact module names or dotted namespace prefixes.

---@class divine.TriggerNode
---@field triggers? divine.Triggers

---@class divine.TriggerController
---@field load fun(id: divine.NodeId)

---@alias divine.Pending table<divine.NodeId, (fun())[]>
---@alias divine.ModuleIndex table<string, table<divine.NodeId, boolean>>

local M = {}

---@param message string
---Always raises; no successful return.
---@return nil
local function fail(message) error("divine triggers: " .. message, 0) end

---@param value any Untrusted trigger list, validated before registration.
---@param label string
---@return nil
local function validate_strings(value, label)
  if type(value) ~= "table" or not vim.islist(value) then fail(label .. " must be a list") end
  for _, item in ipairs(value) do
    if type(item) ~= "string" or item == "" then
      fail(label .. " entries must be nonempty strings")
    end
  end
end

local key_modes = { n = true, x = true, s = true, i = true, t = true, o = true }
local string_triggers = { events = true, commands = true, filetypes = true, modules = true }

---@param values any
---@param keys table<string, boolean>
---@return nil
local function validate_keys(values, keys)
  if type(values) ~= "table" or not vim.islist(values) then fail("keys must be a list") end
  for _, key in ipairs(values) do
    if type(key) ~= "table" or type(key.lhs) ~= "string" or key.lhs == "" then
      fail("keys require lhs")
    end
    for field in pairs(key) do
      if field ~= "lhs" and field ~= "mode" then fail("unknown key field " .. field) end
    end
    local mode = key.mode or "n"
    if not key_modes[mode] then fail("unsupported key mode " .. tostring(mode)) end
    local signature = mode .. ":" .. key.lhs
    if keys[signature] then fail("key conflict: " .. key.lhs) end
    keys[signature] = true
  end
end

---@param nodes table<divine.NodeId, divine.TriggerNode>
---@return divine.NodeId[]
local function validate(nodes)
  local ids = vim.tbl_keys(nodes)
  table.sort(ids)

  ---@type table<string, boolean>, table<string, boolean>
  local commands, keys = {}, {}

  -- Validate the full registration before changing editor state.
  for _, id in ipairs(ids) do
    if type(nodes[id]) ~= "table" then fail("node " .. tostring(id) .. " must be a table") end
    local triggers = nodes[id].triggers or {}
    if type(triggers) ~= "table" then fail("triggers must be a table") end
    for kind, values in pairs(triggers) do
      if kind == "keys" then
        validate_keys(values, keys)
      elseif string_triggers[kind] then
        validate_strings(values, kind)
      else
        fail("unknown trigger kind " .. tostring(kind))
      end
    end
    for _, event in ipairs(triggers.events or {}) do
      if vim.fn.exists("##" .. event) ~= 1 then fail("unknown event " .. event) end
    end
    for _, name in ipairs(triggers.commands or {}) do
      if not name:match("^[A-Z][A-Za-z0-9]*$") then fail("invalid command " .. name) end
      if commands[name] or vim.fn.exists(":" .. name) == 2 then
        fail("command conflict: " .. name)
      end
      commands[name] = true
    end
  end
  return ids
end

---@param name string
---@param request fun()
---@return fun()
local function bind_command(name, request)
  vim.api.nvim_create_user_command(name, function(args)
    request()
    if vim.fn.exists(":" .. name) ~= 2 then
      fail("loaded target did not define command " .. name)
    end
    local range = ""
    if args.range == 1 then range = tostring(args.line1) end
    if args.range == 2 then range = args.line1 .. "," .. args.line2 end

    -- Reparse raw arguments to preserve escaped whitespace, quotes and the
    -- target command's nargs semantics.
    vim.cmd(args.mods .. " " .. range .. name .. (args.bang and "!" or "") .. " " .. args.args)
  end, {
    nargs = "*",
    bang = true,
    range = true,
    addr = "other",
    complete = function(_, line, cursor)
      request()
      return vim.fn.getcompletion(line:sub(1, cursor), "cmdline")
    end,
  })
  local stub = vim.api.nvim_get_commands({ builtin = false })[name]
  return function()
    if vim.deep_equal(vim.api.nvim_get_commands({ builtin = false })[name], stub) then
      pcall(vim.api.nvim_del_user_command, name)
    end
  end
end

---@param key divine.KeyTrigger
---@param request fun()
---@return fun()
local function bind_key(key, request)
  local mode = key.mode or "n"
  local lhs = key.lhs

  ---@return string?
  local function callback()
    local count, register = vim.v.count, vim.v.register
    if mode == "o" then
      local ok, err = pcall(request)
      if not ok then
        -- An expression error alone leaves the operator pending. Report
        -- the retained failure and cancel instead of replaying the key.
        vim.api.nvim_echo({ { tostring(err), "ErrorMsg" } }, true, { err = true })
        return "<Esc>"
      end

      -- Keep the pending operator in Neovim. The leading no-op allows the
      -- same lhs to be remapped to its newly installed definition.
      return "<Ignore>" .. lhs
    end
    request()
    local prefix = ""
    if mode == "n" or mode == "x" then
      if register ~= '"' then prefix = '"' .. register end
      if count > 0 then prefix = prefix .. count end
    end
    vim.api.nvim_feedkeys(
      vim.api.nvim_replace_termcodes(prefix .. lhs, true, false, true),
      "mi",
      false
    )
  end
  vim.keymap.set(mode, lhs, callback, {
    silent = true,
    desc = "divine lazy trigger",
    expr = mode == "o",
    remap = mode == "o",
  })
  for _, mapping in ipairs(vim.api.nvim_get_keymap(mode)) do
    if mapping.callback == callback then lhs = mapping.lhs end
  end
  return function()
    for _, mapping in ipairs(vim.api.nvim_get_keymap(mode)) do
      if mapping.callback == callback then pcall(vim.keymap.del, mode, mapping.lhs) end
    end
  end
end

---@param modules divine.ModuleIndex
---@param pending divine.Pending
---@param load fun(id: divine.NodeId)
---@return nil
local function install_searcher(modules, pending, load)
  if not next(modules) then return end
  ---@type table<string, boolean>
  local busy = {}

  ---@param name string
  ---@return nil
  local function demand(name)
    -- A node may subscribe to both a parent namespace and the exact name.
    -- Resolve all prefixes before loading to preserve the global node order.
    local matches = {}
    local prefix = name
    while prefix do
      if modules[prefix] then
        for id in pairs(modules[prefix]) do
          matches[id] = true
        end
      end
      prefix = prefix:match("^(.*)%.")
    end
    if not next(matches) then return end
    local ids = vim.tbl_keys(matches)
    table.sort(ids)
    for _, id in ipairs(ids) do
      if pending[id] then load(id) end
    end
  end

  ---@param name string
  ---@return (fun(): any)|string loader_or_error
  local function searcher(name)
    if busy[name] then return "\n\tdivine: recursive module lookup " .. name end
    if next(modules) then
      busy[name] = true
      local ok, err = pcall(demand, name)
      busy[name] = nil
      if not ok then error(err, 0) end
    end

    -- Continue the existing searcher chain, which now sees prepared runtimes.
    local loaded = package.loaded[name]
    if loaded ~= nil then
      return function() return loaded end
    end
    return "\n\tdivine: no module loader (runtime preparation complete)"
  end

  -- Removing the active searcher would shift Lua's next searcher index.
  table.insert(package.loaders, 2, searcher)
end

---@param controller divine.TriggerController Only load(node_id) is required.
---@param nodes table<divine.NodeId, divine.TriggerNode>
---@return divine.Cleanup cleanup Removes a node's remaining trigger stubs.
---@return divine.Activate activate Installs pending keys and handles open filetypes once.
function M.register(controller, nodes)
  if
    type(controller) ~= "table"
    or type(controller.load) ~= "function"
    or type(nodes) ~= "table"
  then
    fail("register requires a controller and nodes")
  end
  local ids = validate(nodes)
  -- Each pending node owns its removal callbacks. Drop the entry before
  -- invoking them so recursive cleanup is harmless.
  ---@type divine.Pending
  local pending = {}

  ---@param id divine.NodeId
  ---@return nil
  local function cleanup(id)
    local removers = pending[id]
    if not removers then return end
    pending[id] = nil
    for _, remove in ipairs(removers) do
      remove()
    end
  end

  ---@param id divine.NodeId
  ---@return nil
  local function load(id)
    cleanup(id)
    controller.load(id)
  end

  local events = require("divine.triggers.events").new(pending, load)
  ---@type divine.ModuleIndex
  local modules = {}
  ---@type { id: divine.NodeId, key: divine.KeyTrigger }[]
  local bindings = {}
  for _, id in ipairs(ids) do
    pending[id] = {}
    local triggers = nodes[id].triggers or {}
    events.add(id, triggers)
    for _, name in ipairs(triggers.commands or {}) do
      table.insert(pending[id], bind_command(name, function() load(id) end))
    end
    for _, key in ipairs(triggers.keys or {}) do
      bindings[#bindings + 1] = { id = id, key = key }
    end
    for _, name in ipairs(triggers.modules or {}) do
      local targets = modules[name] or {}
      modules[name] = targets
      targets[id] = true
      table.insert(pending[id], function()
        targets[id] = nil
        if not next(targets) then modules[name] = nil end
      end)
    end
  end
  install_searcher(modules, pending, load)

  local activated = false
  ---@return nil
  local function activate()
    if activated then return end
    -- Startup configuration may change mapleader or install mappings. Check
    -- every expanded key before installing any of the pending stubs.
    local expanded = {}
    for _, binding in ipairs(bindings) do
      if pending[binding.id] then
        local key = binding.key
        local mode = key.mode or "n"
        local signature = mode .. ":" .. vim.api.nvim_replace_termcodes(key.lhs, true, true, true)
        if expanded[signature] or vim.fn.maparg(key.lhs, mode) ~= "" then
          fail("key conflict: " .. key.lhs)
        end
        expanded[signature] = true
      end
    end
    activated = true
    for _, binding in ipairs(bindings) do
      local id = binding.id
      if pending[id] then
        table.insert(pending[id], bind_key(binding.key, function() load(id) end))
      end
    end
    events.activate()
  end
  return cleanup, activate
end

return M
