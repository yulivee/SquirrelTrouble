-- Feeder coverage: which feeders count as stocked for region health and which
-- positions a stocked feeder protects from belt theft. Leaf module: region
-- recompute requires it directly, because requiring feeders.module from there
-- would cycle (feeders.module -> regions.module -> recompute).

local constants = require("scripts.constants")
local inventory_ops = require("scripts.feeders.inventory")

local get_nut_count = inventory_ops.get_nut_count
local is_stocked = inventory_ops.is_stocked

local M = {}

-- The same radius for every feeder tier for now. The data-stage placement
-- visualisation reads the constant directly, because it cannot call runtime code.
function M.protection_radius(_feeder_name)
  return constants.squirrel_feeder_protection_radius
end

function M.region_credit(surface, area)
  local feeders = surface.find_entities_filtered({
    area = area,
    name = constants.feeder_entity_names
  })

  local stocked_feeders = 0
  local stocked_feeder_credit = 0

  for _, feeder in ipairs(feeders) do
    if is_stocked(get_nut_count(feeder)) then
      stocked_feeders = stocked_feeders + 1
      stocked_feeder_credit = stocked_feeder_credit
        + (constants.stocked_feeder_bonus_by_name[feeder.name] or constants.stocked_feeder_bonus_per_feeder)
    end
  end

  return {
    feeder_count = #feeders,
    stocked_feeders = stocked_feeders,
    stocked_feeder_credit = stocked_feeder_credit
  }
end

local function square_around(position, radius)
  return {
    left_top = {x = position.x - radius, y = position.y - radius},
    right_bottom = {x = position.x + radius, y = position.y + radius}
  }
end

local function boxes_overlap(a, b)
  return a.left_top.x <= b.right_bottom.x and b.left_top.x <= a.right_bottom.x
    and a.left_top.y <= b.right_bottom.y and b.left_top.y <= a.right_bottom.y
end

local function largest_protection_radius()
  local largest = 0
  for _, name in ipairs(constants.feeder_entity_names) do
    largest = math.max(largest, M.protection_radius(name))
  end
  return largest
end

-- Returns the stocked feeder that protects the position, or nil. Each feeder
-- protects a square with a half-size of its own protection radius. The search
-- uses the largest radius of all feeder names, then keeps only the feeders
-- whose own square reaches the position.
function M.find_protecting_feeder(surface_index, position)
  local surface = game.surfaces[surface_index]
  if not surface then
    return nil
  end

  local candidates = surface.find_entities_filtered({
    area = square_around(position, largest_protection_radius()),
    name = constants.feeder_entity_names
  })

  for _, feeder in ipairs(candidates) do
    local own_area = square_around(position, M.protection_radius(feeder.name))
    if boxes_overlap(own_area, feeder.bounding_box) and is_stocked(get_nut_count(feeder)) then
      return feeder
    end
  end

  return nil
end

return M
