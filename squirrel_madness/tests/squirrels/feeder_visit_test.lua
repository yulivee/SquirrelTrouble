-- Behavioral tests for scripts/squirrels/feeder_visit.lua.

local constants = require("scripts.constants")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local theft_scene = require("tests.squirrels.theft_scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local CHEST_ORIGIN = scene.CHEST_ORIGIN
local fell_trees = theft_scene.fell_trees
local run_real_ticks = theft_scene.run_real_ticks
local spawn_forest = scene.spawn_forest
local surface = scene.surface
local track_entity = scene.track_entity

local function player()
  return game.players[1]
end

describe("squirrels.feeder_visit in the game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  for _, feeder_name in ipairs({constants.names.feeder, constants.names.steel_feeder}) do
    it("lets squirrels visit a stocked " .. feeder_name .. ", eat nuts, and then leave", function()
      spawn_forest(18, BELT_ORIGIN)
      local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
      local feeder = track_entity(surface().create_entity({
        name = feeder_name,
        position = {x = BELT_ORIGIN.x + 9, y = BELT_ORIGIN.y + 1},
        force = game.forces.player
      }))

      local inventory = feeder.get_inventory(defines.inventory.chest)
      assert.is_not_nil(inventory)
      assert.equal(constants.stocked_feeder_threshold, inventory.insert({
        name = constants.names.nut,
        count = constants.stocked_feeder_threshold
      }))

      player().teleport({x = BELT_ORIGIN.x - 10, y = BELT_ORIGIN.y}, surface())

      remote.call(
        constants.mod_name,
        "debug_advance_squirrel_runtime",
        constants.squirrel_idle_pause_max
          + constants.squirrel_move_timeout
          + constants.squirrel_feeder_visit_duration
      )

      local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

      assert.is_not_nil(snapshot)
      assert.is_true(inventory.get_item_count(constants.names.nut) < constants.stocked_feeder_threshold)
      assert.is_false(snapshot.mode == "blocking" and snapshot.intent == "feed")
    end)
  end

  it("lets a pressured squirrel eat at a feeder without carrying anything away", function()
    local trees = spawn_forest(18, CHEST_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)
    player().teleport({x = CHEST_ORIGIN.x - 12, y = CHEST_ORIGIN.y}, surface())
    local feeder = track_entity(surface().create_entity({
      name = constants.names.feeder,
      position = {x = CHEST_ORIGIN.x + 8, y = CHEST_ORIGIN.y - 4},
      force = game.forces.player
    }))
    local inventory = feeder.get_inventory(defines.inventory.chest)
    assert.equal(60, inventory.insert({name = constants.names.nut, count = 60}))
    fell_trees(trees, 8)
    local carried_anything = false

    run_real_ticks(function()
      -- Squirrels came to the feeder and ate there, but carried nothing away.
      assert.is_true(inventory.get_item_count(constants.names.nut) < 60)
      assert.is_false(carried_anything)
    end, function()
      for squirrel_id in pairs(storage.squirrels) do
        local squirrel = squirrels.snapshot(squirrel_id)
        carried_anything = carried_anything or (squirrel ~= nil and squirrel.carrying ~= nil)
      end
    end)
  end)
end)
