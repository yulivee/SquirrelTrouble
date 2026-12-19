-- Behavioral tests for scripts/selection/feeder.lua: the feeder overlay that
-- shows a player the protection radius of a selected feeder.

local feeders = require("scripts.feeders.module")
local selection = require("scripts.selection.module")
local constants = require("scripts.constants")

local ORIGIN = {x = 1500, y = 1500}
local spawned

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

describe("selection feeder overlay", function()
  before_each(function()
    storage.feeders = {}
    spawned = {}
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()

    for _, existing in ipairs(surface().find_entities_filtered({
      position = ORIGIN,
      radius = 40,
      name = constants.feeder_entity_names
    })) do
      existing.destroy()
    end
  end)

  after_each(function()
    selection.feeder.clear_overlay(player().index)
    for _, entity in ipairs(spawned or {}) do
      if entity and entity.valid then
        entity.destroy()
      end
    end
  end)

  it("draws the overlay with the radius that the protection check uses", function()
    local feeder = surface().create_entity({
      name = constants.names.steel_feeder,
      position = ORIGIN,
      force = game.forces.player
    })
    assert.is_not_nil(feeder)
    spawned[#spawned + 1] = feeder
    assert.equal(20, feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = 20
    }))

    selection.feeder.render_overlay(player(), feeder)
    local overlay = selection.feeder.overlay_state(player().index)

    assert.is_table(overlay)
    assert.equal(feeders.protection_radius(feeder.name), overlay.radius)
  end)
end)
