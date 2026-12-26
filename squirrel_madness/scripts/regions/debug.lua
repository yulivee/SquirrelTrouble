-- Debug-only region access for the remote debug interface and for tests.
-- Gameplay code reads regions through the report functions in
-- scripts/regions/module.lua and must not require this file: these functions
-- skip the refresh queue.
local regions = require("scripts.regions.module")
local store = require("scripts.regions.store")
local recompute = require("scripts.regions.recompute")

local M = {}

-- Recomputes the region at position now, even when it is clean, and returns
-- its report.
---@param surface LuaSurface
---@param position MapPosition
---@param tick integer?
---@return RegionReport
function M.force_recompute_at_position(surface, position, tick)
  local coord = store.position_to_region_coord(position)
  return regions.serialize(recompute.recompute_region(surface, coord.x, coord.y, tick))
end

-- Returns the stored region record at position, including its event lists.
---@param surface LuaSurface
---@param position MapPosition
---@return Region
function M.get_raw_region_at_position(surface, position)
  local coord = store.position_to_region_coord(position)
  return store.get_or_create(surface.index, coord.x, coord.y)
end

return M
