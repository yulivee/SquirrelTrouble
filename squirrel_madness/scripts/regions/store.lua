local constants = require("scripts.constants")
local math_ops = require("scripts.regions.math")
local factors = require("scripts.regions.factors")

local region_key = math_ops.region_key

local M = {}

function M.position_to_region_coord(position)
  return {
    x = math.floor(position.x / constants.region_tile_span),
    y = math.floor(position.y / constants.region_tile_span)
  }
end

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

function M.region_intersects_circle(region_x, region_y, position, radius)
  local area = M.region_area(region_x, region_y)
  local nearest_x = math.max(area.left_top.x, math.min(position.x, area.right_bottom.x))
  local nearest_y = math.max(area.left_top.y, math.min(position.y, area.right_bottom.y))
  local dx = position.x - nearest_x
  local dy = position.y - nearest_y
  return ((dx * dx) + (dy * dy)) <= (radius * radius)
end

function M.get_surface_regions(surface_index)
  storage.regions[surface_index] = storage.regions[surface_index] or {}
  return storage.regions[surface_index]
end

function M.region_forest_mass(region)
  return math.max((region.tree_count or 0) + (region.sapling_count or 0), 0)
end

function M.region_cluster_weight(region)
  return math.max(M.region_forest_mass(region), 1)
end

function M.region_is_cluster_candidate(region)
  return M.region_forest_mass(region) >= constants.survey_cluster_min_tree_count
end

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

function M.get_or_create(surface_index, region_x, region_y)
  local surface_regions = M.get_surface_regions(surface_index)
  local key = region_key(region_x, region_y)
  surface_regions[key] = surface_regions[key] or M.default_region(surface_index, region_x, region_y)
  return M.ensure_region_shape(surface_regions[key], surface_index, region_x, region_y)
end

return M
