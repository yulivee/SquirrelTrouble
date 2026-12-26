-- Behavioral tests for scripts/relocation.lua against a real forest.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local relocation = require("scripts.relocation")

local ORIGIN = {x = 3000, y = 3000}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("relocation", function()
  local area ---@type {left_top: MapPosition, right_bottom: MapPosition}

  local function clear_region()
    for _, entity in ipairs(surface().find_entities_filtered({area = area})) do
      if entity.valid and entity.type ~= "character" then
        entity.destroy()
      end
    end
  end

  before_each(function()
    local origin_coord = regions.position_to_region_coord(ORIGIN)
    area = regions.region_area(origin_coord.x + 1, origin_coord.y)
    local center = {x = area.left_top.x + 32, y = area.left_top.y + 32}
    surface().request_to_generate_chunks(center, 3)
    surface().force_generate_chunk_requests()

    local tiles = {}
    for x = area.left_top.x, area.right_bottom.x - 1 do
      for y = area.left_top.y, area.right_bottom.y - 1 do
        tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
      end
    end
    surface().set_tiles(tiles, true)
    clear_region()
    storage.regions = {}
  end)

  after_each(function()
    clear_region()
    storage.regions = {}
  end)

  it("counts each nut tree of a destination once", function()
    local placed = 0
    for x = area.left_top.x + 4, area.right_bottom.x - 4, 5 do
      for y = area.left_top.y + 4, area.right_bottom.y - 4, 5 do
        local name = placed < 5 and constants.names.nut_tree or "tree-01"
        assert.is_not_nil(surface().create_entity({name = name, position = {x = x, y = y}, force = "neutral"}))
        placed = placed + 1
      end
    end

    local _, candidates = relocation.find_destination(surface(), ORIGIN, game.tick)
    local coord = regions.position_to_region_coord(area.left_top)
    local destination
    for _, candidate in ipairs(candidates) do
      if candidate.region_x == coord.x and candidate.region_y == coord.y then
        destination = candidate
      end
    end

    assert.is_table(destination)
    assert.equal(placed, destination.tree_mass)
  end)
end)
