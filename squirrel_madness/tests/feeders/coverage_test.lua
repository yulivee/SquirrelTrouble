-- Behavioral tests for scripts/feeders/coverage.lua through the feeders module
-- interface: region credit for an area, the protection check for a position,
-- and the protection radius that the placement display draws.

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

local function spawn_feeder(name, position, nuts)
  local feeder = surface().create_entity({
    name = name,
    position = position,
    force = game.forces.player
  })
  assert.is_not_nil(feeder)
  spawned[#spawned + 1] = feeder

  if nuts > 0 then
    assert.equal(nuts, feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = nuts
    }))
  end

  return feeder
end

describe("feeders coverage", function()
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

  it("gives region credit by tier for stocked feeders and ignores feeders below the stock threshold", function()
    spawn_feeder(constants.names.feeder, {x = ORIGIN.x, y = ORIGIN.y}, 20)
    spawn_feeder(constants.names.steel_feeder, {x = ORIGIN.x + 4, y = ORIGIN.y}, 20)
    spawn_feeder(constants.names.feeder, {x = ORIGIN.x + 8, y = ORIGIN.y}, 19)

    local credit = feeders.region_credit(surface(), {
      left_top = {x = ORIGIN.x - 10, y = ORIGIN.y - 10},
      right_bottom = {x = ORIGIN.x + 20, y = ORIGIN.y + 10}
    })

    assert.equal(3, credit.feeder_count)
    assert.equal(2, credit.stocked_feeders)
    -- Wooden feeder 12 + steel feeder 18; the 19-nut feeder gives nothing.
    assert.equal(30, credit.stocked_feeder_credit)
  end)

  it("protects a position near a stocked feeder and returns that feeder", function()
    local feeder = spawn_feeder(constants.names.feeder, ORIGIN, 20)
    local radius = feeders.protection_radius(feeder.name)

    local near = {x = ORIGIN.x + radius - 1, y = ORIGIN.y}
    local far = {x = ORIGIN.x + radius + 3, y = ORIGIN.y}

    assert.equal(feeder, feeders.find_protecting_feeder(surface().index, near))
    assert.is_nil(feeders.find_protecting_feeder(surface().index, far))
  end)

  it("does not protect a position near a feeder below the stock threshold", function()
    spawn_feeder(constants.names.feeder, ORIGIN, 19)

    assert.is_nil(feeders.find_protecting_feeder(surface().index, {x = ORIGIN.x + 2, y = ORIGIN.y}))
  end)

  it("draws the placement display with the radius that the protection check uses", function()
    local feeder = spawn_feeder(constants.names.steel_feeder, ORIGIN, 20)

    selection.feeder.render_overlay(player(), feeder)
    local overlay = selection.feeder.overlay_state(player().index)

    assert.is_table(overlay)
    assert.equal(feeders.protection_radius(feeder.name), overlay.radius)
  end)
end)
