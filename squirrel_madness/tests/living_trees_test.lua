-- Behavioral tests for scripts/living_trees.lua against real tree entities.

local constants = require("scripts.constants")
local living_trees = require("scripts.living_trees")

local ORIGIN = {x = 2700, y = 2700}
local AREA = {
  left_top = {x = ORIGIN.x - 16, y = ORIGIN.y - 16},
  right_bottom = {x = ORIGIN.x + 16, y = ORIGIN.y + 16}
}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function clear_area()
  for _, entity in ipairs(surface().find_entities_filtered({area = AREA})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

---@param name string
---@param column integer
---@return LuaEntity
local function place(name, column)
  local entity = surface().create_entity({
    name = name,
    position = {x = ORIGIN.x - 12 + (column * 3), y = ORIGIN.y},
    force = "neutral"
  })
  assert.is_not_nil(entity)
  ---@cast entity -?
  return entity
end

describe("living trees", function()
  before_each(function()
    surface().request_to_generate_chunks(ORIGIN, 1)
    surface().force_generate_chunk_requests()
    clear_area()
  end)

  after_each(clear_area)

  it("counts vanilla trees, nut trees and picked nut trees as living", function()
    for column, name in ipairs({"tree-01", constants.names.nut_tree, constants.names.nut_tree_harvested}) do
      assert.is_true(living_trees.is_living(place(name, column)))
    end

    assert.equal(3, living_trees.count(surface(), AREA))
  end)

  it("does not count saplings, dead trunks or other entities as living", function()
    local names = {
      constants.names.nut_sapling,
      "dry-tree",
      "dead-tree-desert",
      "dead-grey-trunk",
      "dead-dry-hairy-tree",
      "wooden-chest"
    }
    for column, name in ipairs(names) do
      assert.is_false(living_trees.is_living(place(name, column)))
    end

    assert.equal(0, living_trees.count(surface(), AREA))
  end)

  it("counts each nut tree once and adds saplings to the forest mass", function()
    assert.equal(14, living_trees.forest_mass({tree_count = 12, nut_tree_count = 5, sapling_count = 2}))
  end)
end)
