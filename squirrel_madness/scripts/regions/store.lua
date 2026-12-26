local constants = require("scripts.constants")
local living_trees = require("scripts.living_trees")
local math_ops = require("scripts.regions.math")
local factors = require("scripts.regions.factors")

local M = {}

---@class RegionEvent
---@field tick integer
---@field amount number

-- A region as it is stored. Its pollution is called rolling_pollution in the reports.
---@class Region : RegionFactors
---@field surface_index integer
---@field region_x integer
---@field region_y integer
---@field last_updated_tick integer
---@field dirty boolean
---@field pollution number
---@field last_pollution_sample_tick integer?
---@field pollution_samples number[]
---@field tree_loss_events RegionEvent[]
---@field squirrel_death_events RegionEvent[]
---@field rough_handling_events RegionEvent[]
---@field relocation_events RegionEvent[]

---@class RegionCoord
---@field x integer
---@field y integer

---@param position MapPosition
---@return RegionCoord
function M.position_to_region_coord(position)
  return {
    x = math.floor(position.x / constants.region_tile_span),
    y = math.floor(position.y / constants.region_tile_span)
  }
end

---@param region_x integer
---@param region_y integer
---@return Area
function M.region_area(region_x, region_y)
  local left = region_x * constants.region_tile_span
  local top = region_y * constants.region_tile_span

  return {
    left_top = {x = left, y = top},
    right_bottom = {
      x = left + constants.region_tile_span,
      y = top + constants.region_tile_span
    }
  }
end

---@param region_x integer
---@param region_y integer
---@param position MapPosition
---@param radius number
---@return boolean
function M.region_intersects_circle(region_x, region_y, position, radius)
  local area = M.region_area(region_x, region_y)
  local nearest_x = math.max(area.left_top.x, math.min(position.x --[[@as number]], area.right_bottom.x))
  local nearest_y = math.max(area.left_top.y, math.min(position.y --[[@as number]], area.right_bottom.y))
  local dx = position.x - nearest_x
  local dy = position.y - nearest_y
  return ((dx * dx) + (dy * dy)) <= (radius * radius)
end

---@param surface_index integer
---@return table<string, Region>
function M.get_surface_regions(surface_index)
  storage.regions[surface_index] = storage.regions[surface_index] or {}
  return storage.regions[surface_index]
end

---@param region {tree_count: number?, sapling_count: number?}
---@return number
function M.region_cluster_weight(region)
  return math.max(living_trees.forest_mass(region), 1)
end

---@param region {tree_count: number?, sapling_count: number?}
---@return boolean
function M.region_is_cluster_candidate(region)
  return living_trees.forest_mass(region) >= constants.survey_cluster_min_tree_count
end

---@param region table
---@param surface_index integer
---@param region_x integer
---@param region_y integer
---@return Region
function M.ensure_region_shape(region, surface_index, region_x, region_y)
  region.surface_index = region.surface_index or surface_index
  region.region_x = region.region_x or region_x
  region.region_y = region.region_y or region_y
  factors.apply_defaults(region)
  region.last_updated_tick = region.last_updated_tick or 0
  region.dirty = region.dirty ~= false
  region.tree_loss_events = region.tree_loss_events or {}
  region.squirrel_death_events = region.squirrel_death_events or {}
  region.rough_handling_events = region.rough_handling_events or {}
  region.relocation_events = region.relocation_events or {}
  region.pollution_samples = region.pollution_samples or {}
  region.drivers = region.drivers or {}
  return region
end

---@param surface_index integer
---@param region_x integer
---@param region_y integer
---@return Region
function M.default_region(surface_index, region_x, region_y)
  return M.ensure_region_shape({
    surface_index = surface_index,
    region_x = region_x,
    region_y = region_y,
    dirty = true,
    tree_loss_events = {},
    squirrel_death_events = {},
    rough_handling_events = {},
    relocation_events = {},
    pollution_samples = {},
    drivers = {}
  }, surface_index, region_x, region_y)
end

---@param surface_index integer
---@param region_x integer
---@param region_y integer
---@return Region
function M.get_or_create(surface_index, region_x, region_y)
  local surface_regions = M.get_surface_regions(surface_index)
  local key = math_ops.region_key(region_x, region_y)
  surface_regions[key] = surface_regions[key] or M.default_region(surface_index, region_x, region_y)
  return M.ensure_region_shape(surface_regions[key], surface_index, region_x, region_y)
end

return M
