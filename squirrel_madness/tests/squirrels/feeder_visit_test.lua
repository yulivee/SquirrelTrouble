-- Behavioral tests for scripts/squirrels/feeder_visit.lua.

local constants = require("scripts.constants")
local belt_ops = require("scripts.squirrels.belt")
local excursion = require("scripts.squirrels.excursion")
local feeder_visit = require("scripts.squirrels.feeder_visit")
local field = require("tests.squirrels.field")
local movement_ops = require("scripts.squirrels.movement")
local scene = require("tests.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")
local theft_scene = require("tests.squirrels.theft_scene")
local variant_ops = require("scripts.squirrels.variant")

local TICK = field.TICK
local at = field.at
local surface = field.surface

local BELT_ORIGIN = theft_scene.BELT_ORIGIN
local CHEST_ORIGIN = theft_scene.CHEST_ORIGIN
local fell_trees = theft_scene.fell_trees
local run_real_ticks = theft_scene.run_real_ticks
local spawn_forest = scene.spawn_forest
local track_entity = scene.track_entity

local function player()
  return game.players[1]
end

describe("squirrels.feeder_visit", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  ---@param nut_count integer
  ---@return LuaEntity
  ---@return LuaInventory
  local function place_feeder(nut_count)
    return field.place_filled(constants.names.feeder, constants.names.nut, nut_count, at(4, 0))
  end

  -- The action is due, and the visit ends with the next tick. The squirrel moves, so each step must stop it.
  ---@param feeder LuaEntity
  ---@param nibbles integer
  ---@return SquirrelRecord
  local function spawn_visitor(feeder, nibbles)
    local record = field.spawn_squirrel(at(2, 0), at(-6, 0))
    record.mode = "blocking"
    record.intent = "feed"
    record.target = target_ops.serialize_target(feeder, "feeder", constants.names.nut, 1)
    record.feeder_nibbles_remaining = nibbles
    record.action_due_tick = TICK
    record.blocking_until_tick = TICK + 1
    movement_ops.move_entity(record.entity, at(3, 0))
    return record
  end

  ---@param record SquirrelRecord
  local function perform_step(record)
    feeder_visit.perform_feeder_visit(record, record.entity, TICK)
  end

  ---@param record SquirrelRecord
  local function assert_went_home(record)
    assert.equal("roam", record.mode)
    assert.is_nil(record.target)
    assert.is_nil(record.feeder_nibbles_remaining)
    assert.same(at(-6, 0), record.destination)
  end

  it("starts with the end of what the squirrel did before", function()
    local feeder = place_feeder(10)
    local belt = field.place("transport-belt", at(0, 0))
    local record = field.spawn_squirrel(at(0, 0), at(-6, 0))
    record.destination = at(1, 1)
    record.arrival_distance = 0.1
    excursion.set_excursion_focus(record, target_ops.serialize_target(belt, "belt", "iron-plate", 1), "steal")
    belt_ops.begin_belt_ride(record, record.entity, belt, belt_ops.free_place(belt, 1))
    variant_ops.ensure_entity_variant(record, constants.names.squirrel_sitting, belt.direction)

    feeder_visit.start_feeder_visit(record, record.entity, feeder, TICK)

    assert.equal("blocking", record.mode)
    assert.equal("feed", record.intent)
    assert.equal("feeder", record.target.target_type)
    assert.equal(feeder, record.target.entity)
    assert.equal(TICK, record.action_due_tick)
    assert.equal(TICK + constants.squirrel_feeder_visit_duration, record.blocking_until_tick)
    assert.equal(TICK + constants.squirrel_decision_interval, record.next_decision_tick)
    assert.equal(constants.names.squirrel, record.entity.name)
    assert.equal(defines.command.stop, record.entity.commandable.command.type)
    assert.is_nil(record.destination)
    assert.is_nil(record.arrival_distance)
    assert.is_nil(record.belt_ride)
    assert.same({}, storage.squirrel_active_belt_riders)
    assert.is_nil(record.excursion_target)
    assert.is_nil(record.excursion_intent)
  end)

  it("lets the squirrel eat more nuts when the habitat pressure is high", function()
    local feeder = place_feeder(10)

    for pressure, nuts in pairs({[0] = 1, [34] = 1, [35] = 2, [70] = 3}) do
      field.set_habitat_pressure(pressure)
      local record = field.spawn_squirrel(at(2, 0), at(-6, 0))
      feeder_visit.start_feeder_visit(record, record.entity, feeder, TICK)
      assert.equal(nuts, record.feeder_nibbles_remaining)
    end
  end)

  it("goes on until the squirrel has eaten its last nut", function()
    field.set_habitat_pressure(0)
    local feeder, inventory = place_feeder(10)
    local record = spawn_visitor(feeder, 2)

    perform_step(record)

    assert.equal(9, inventory.get_item_count(constants.names.nut))
    assert.equal("blocking", record.mode)
    assert.equal("feed", record.intent)
    assert.equal(1, record.feeder_nibbles_remaining)
    assert.equal(TICK + constants.squirrel_feeder_nibble_interval, record.action_due_tick)
    assert.equal(defines.command.stop, record.entity.commandable.command.type)
    -- The region counts the nuts in its feeders again.
    assert.is_true(select(2, next(storage.regions[surface().index])).dirty)

    perform_step(record)

    assert.equal(8, inventory.get_item_count(constants.names.nut))
    assert_went_home(record)
  end)

  it("lets the squirrel eat nuts of every quality, one at a time", function()
    local feeder, inventory = field.place_filled(constants.names.steel_feeder, constants.names.nut, 1, at(4, 0))
    -- The base game has this quality besides "normal", so the test needs no other mod.
    assert.equal(2, inventory.insert({name = constants.names.nut, count = 2, quality = "quality-unknown"}))
    local record = spawn_visitor(feeder, 5)

    for eaten = 1, 3 do
      perform_step(record)
      assert.equal(3 - eaten, inventory.get_item_count())
      assert.equal(5 - eaten, record.feeder_nibbles_remaining)
    end
    perform_step(record)

    assert_went_home(record)
  end)

  -- One name sorts before the name of the nut, the other one after it.
  for _, other_item in ipairs({"coal", "wood"}) do
    it("lets the squirrel eat only the nuts when the feeder also holds " .. other_item, function()
      local feeder, inventory = field.place_filled(constants.names.steel_feeder, other_item, 3, at(4, 0))
      assert.equal(2, inventory.insert({name = constants.names.nut, count = 2, quality = "quality-unknown"}))

      perform_step(spawn_visitor(feeder, 2))

      assert.equal(3, inventory.get_item_count(other_item))
      assert.equal(4, inventory.get_item_count())
    end)
  end

  it("ends without eating when the time is over", function()
    local feeder, inventory = place_feeder(10)
    local record = spawn_visitor(feeder, 2)
    record.blocking_until_tick = TICK

    perform_step(record)

    assert.equal(10, inventory.get_item_count(constants.names.nut))
    assert_went_home(record)
  end)

  it("ends without eating when the squirrel has no nut left to eat", function()
    local feeder, inventory = place_feeder(10)
    local record = spawn_visitor(feeder, 0)

    perform_step(record)

    assert.equal(10, inventory.get_item_count(constants.names.nut))
    assert_went_home(record)
  end)

  it("ends when the feeder is empty", function()
    local feeder, inventory = place_feeder(10)
    local record = spawn_visitor(feeder, 2)
    inventory.clear()

    perform_step(record)

    assert_went_home(record)
  end)

  it("ends when the feeder is gone", function()
    local feeder = place_feeder(10)
    local record = spawn_visitor(feeder, 2)
    feeder.destroy()

    perform_step(record)

    assert_went_home(record)
  end)
end)

tags("slow_other")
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
      -- All ticks pass in one call, so the squirrel cannot walk there.
      assert.is_true(storage.squirrels[squirrel_id].entity.teleport({x = feeder.position.x - 1, y = feeder.position.y}))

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
