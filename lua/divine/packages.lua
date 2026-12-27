-- Physical package state belongs to one controller. A configuration failure
-- must not invalidate a package already loaded by this or another unit.
---@alias divine.PackageState 'prepared'|'loading'|'loaded'|'failed'

---@class divine.PackageLoader
---@field prepare fun(members: divine.NodeId[])
---@field load fun(id: divine.NodeId, hook?: divine.LoadHook)
---@field load_after fun(members: divine.NodeId[])

local M = {}

---@param nodes table<divine.NodeId, divine.Node>
---@return divine.PackageLoader
function M.new(nodes)
  ---@type table<divine.NodeId, divine.PackageState>, table<divine.NodeId, string>
  local states, errors = {}, {}
  local loader = {}

  -- A before hook can load another configuration between preparation and
  -- ordinary loading. Check for shared failures at both boundaries.
  ---@param id divine.NodeId
  ---@return divine.PackageState?
  local function status(id)
    local state = states[id]
    if state == "failed" then error(errors[id], 0) end
    assert(state ~= "loading", "divine: reentry while shared package is loading: " .. id)
    return state
  end

  ---@param members divine.NodeId[]
  ---@return nil
  function loader.prepare(members)
    for _, id in ipairs(members) do
      if not status(id) then
        vim.cmd.packadd({ nodes[id].name, bang = true })
        states[id] = "prepared"
      end
    end
  end

  ---@param id divine.NodeId
  ---@param hook? divine.LoadHook
  ---@return nil
  function loader.load(id, hook)
    if status(id) == "loaded" then return end
    states[id] = "loading"
    local ok, err = xpcall(hook or vim.cmd.packadd, debug.traceback, nodes[id].name)
    if not ok then
      -- debug.traceback can preserve non-string errors, including false and nil.
      states[id], errors[id] = "failed", tostring(err)
      error(errors[id], 0)
    end
    states[id] = "loaded"
  end

  ---@param members divine.NodeId[]
  ---@return nil
  function loader.load_after(members)
    local paths = {}
    for _, id in ipairs(members) do
      local path = nodes[id].after_path
      if path then paths[#paths + 1] = path end
    end
    if #paths == 0 then return end
    local after = require("divine.after")
    after.ftdetect(paths)
    after.plugins(paths)
  end

  return loader
end

return M
