-- Behavioral tests for scripts/squirrels/modes.lua. A squirrel that is busy with something else
-- starts each mode. The tests check its record and the command that the game got for it.

local belt_ops = require("scripts.squirrels.belt")
local constants = require("scripts.constants")
local excursion = require("scripts.squirrels.excursion")
local field = require("tests.squirrels.field")
local math2d = require("math2d")
local modes = require("scripts.squirrels.modes")
local roam_ops = require("scripts.squirrels.roam")
local scene = require("tests.scene")
local stash_ops = require("scripts.squirrels.stash")
local target_ops = require("scripts.squirrels.target")
local variant_ops = require("scripts.squirrels.variant")

local BELT_ORIGIN = {x = 1360, y = 144}
local STASH_ID = 7
local TICK = field.TICK
local at = field.at
local place = field.place
local spawn_squirrel = field.spawn_squirrel
local surface = scene.surface

-- A squirrel that sits on a belt and rides along, with loot, a stash, and all fields of the other modes.
---@return SquirrelRecord
---@return LuaEntity
local function spawn_busy_squirrel()
  local record = spawn_squirrel(at(0, 0), at(-6, 0))
  local belt = place("transport-belt", at(3, 0))
  local feeder = place(constants.names.feeder, at(0, 7))

  record.mode = "blocking"
  record.intent = "steal"
  record.carrying = {name = "iron-plate", count = 3, quality = "normal"}
  record.destination = at(3, 0)
  record.arrival_distance = 0.1
  record.blocking_until_tick = TICK + 500
  record.feeder_nibbles_remaining = 2
  excursion.set_excursion_focus(record, target_ops.serialize_target(feeder, "feeder", constants.names.nut, 1), "feed")
  stash_ops.set_record_stash(record, STASH_ID)
  belt_ops.begin_belt_ride(record, record.entity, belt, TICK - 100)
  variant_ops.ensure_entity_variant(record, constants.names.squirrel_sitting, belt.direction)
  assert.equal(1, table_size(storage.squirrel_belt_block_counts))

  return record, belt
end

---@param expected MapPosition
---@param actual MapPosition
local function assert_position(expected, actual)
  assert.is_true(math2d.position.distance(expected, actual) < 0.01)
end

-- The squirrel has the time to run straight to the destination, and the usual time for detours.
---@param record SquirrelRecord
---@param destination MapPosition
---@param arrival_distance number
---@param target LuaEntity?
local function assert_walks_to(record, destination, arrival_distance, target)
  local entity = record.entity
  local command = entity.commandable.command
  local straight_run = math.ceil(math2d.position.distance(entity.position, destination) / entity.speed)
  assert.equal(defines.command.go_to_location, command.type)
  if target then
    assert.equal(target, command.destination_entity)
  else
    assert_position(destination, command.destination --[[@as MapPosition]])
  end
  assert_position(destination, record.destination --[[@as MapPosition]])
  assert.equal(arrival_distance, record.arrival_distance)
  assert.is_true(straight_run > 0)
  assert.equal(TICK + constants.squirrel_move_timeout + straight_run, record.action_due_tick)
  assert.equal(TICK + constants.squirrel_decision_interval, record.next_decision_tick)
end

---@param record SquirrelRecord
---@param destination MapPosition
---@param stash LuaEntity?
local function assert_retreats_to(record, destination, stash)
  assert.equal(constants.names.squirrel, record.entity.name)
  assert_walks_to(record, destination, constants.squirrel_stash_reach, stash)
end

---@param record SquirrelRecord
local function assert_left_the_belt(record)
  assert.is_nil(record.belt_ride)
  assert.same({}, storage.squirrel_belt_block_counts)
  assert.is_nil(record.feeder_nibbles_remaining)
end

---@param record SquirrelRecord
local function assert_no_focus(record)
  assert.is_nil(record.excursion_target)
  assert.is_nil(record.excursion_intent)
end

---@param record SquirrelRecord
---@param report RegionReport?
---@param focus SquirrelTarget?
---@param focus_intent SquirrelIntent?
local function start_roam(record, report, focus, focus_intent)
  modes.start_roam(record, record.entity, TICK, report, focus, focus_intent)
end

describe("squirrels.modes", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  it("lets a squirrel sit where it is after leaving a belt ride to idle", function()
    local record = spawn_busy_squirrel()

    modes.enter_idle(record, record.entity, TICK)

    assert.equal("idle", record.mode)
    assert.is_nil(record.intent)
    assert.is_nil(record.target)
    assert.is_nil(record.destination)
    assert.is_nil(record.arrival_distance)
    assert.equal(TICK + roam_ops.idle_pause_duration(record), record.action_due_tick)
    assert.equal(record.action_due_tick, record.next_decision_tick)
    assert.equal(defines.command.stop, record.entity.commandable.command.type)
    assert.equal(constants.names.squirrel_sitting, record.entity.name)
    assert.equal(STASH_ID, record.stash_id)
    assert_left_the_belt(record)
    assert_no_focus(record)
  end)

  it("sits after running and gets up to run again", function()
    local record = spawn_squirrel(at(0, 0), at(-6, 0))
    start_roam(record)
    local running = record.entity
    running.orientation = 0.75
    running.health = 12
    local start = running.position
    local force = running.force
    local squirrel_id = record.squirrel_id
    local running_unit = running.unit_number

    modes.enter_idle(record, running, TICK)

    local sitting = record.entity
    local sitting_unit = sitting.unit_number
    assert.is_false(running.valid)
    assert.equal(constants.names.squirrel_sitting, sitting.name)
    assert.equal(defines.command.stop, sitting.commandable.command.type)
    assert_position(start, sitting.position)
    assert.equal(force, sitting.force)
    assert.equal(0.75, sitting.orientation)
    assert.equal(12, sitting.health)
    assert.is_nil(storage.squirrel_entity_index[running_unit])
    assert.equal(squirrel_id, storage.squirrel_entity_index[sitting_unit])

    modes.send_home(record, sitting, TICK)

    local leaving = record.entity
    assert.is_false(sitting.valid)
    assert.equal(constants.names.squirrel, leaving.name)
    assert_walks_to(record, at(-6, 0), 0.8)
    assert_position(start, leaving.position)
    assert.equal(force, leaving.force)
    assert.equal(0.75, leaving.orientation)
    assert.equal(12, leaving.health)
    assert.is_nil(storage.squirrel_entity_index[sitting_unit])
    assert.equal(squirrel_id, storage.squirrel_entity_index[leaving.unit_number])
  end)

  it("sends a squirrel home and gives up its stash", function()
    local record = spawn_busy_squirrel()

    modes.send_home(record, record.entity, TICK)

    assert.equal("roam", record.mode)
    assert.is_nil(record.intent)
    assert.is_nil(record.target)
    assert_walks_to(record, at(-6, 0), 0.8)
    assert.equal(constants.names.squirrel, record.entity.name)
    assert.is_nil(record.stash_id)
    assert.is_nil(storage.squirrel_stash_target_counts[STASH_ID])
    assert_left_the_belt(record)
    assert_no_focus(record)
  end)

  it("lets a squirrel retreat to a new stash with its loot", function()
    local record = spawn_busy_squirrel()

    modes.start_retreat(record, record.entity, TICK)

    assert.equal("retreat", record.mode)
    assert.equal("deposit", record.intent)
    assert.equal("stash", record.target.target_type)
    local stash = record.target.entity ---@type LuaEntity
    assert.equal(constants.names.stash, stash.name)
    assert_retreats_to(record, stash.position, stash)
    assert.equal(stash, storage.squirrel_stashes[surface().index][record.stash_id].entity)
    assert.equal(1, storage.squirrel_stash_target_counts[record.stash_id])
    assert.same({name = "iron-plate", count = 3, quality = "normal"}, record.carrying)
    assert.is_nil(record.blocking_until_tick)
    assert_left_the_belt(record)
    assert_no_focus(record)
  end)

  it("lets a squirrel retreat to its home when it can have no stash", function()
    local record = spawn_squirrel(at(0, 0), at(-6, 0))
    record.surface_index = 9999

    modes.start_retreat(record, record.entity, TICK)

    assert.equal("retreat", record.mode)
    assert.is_nil(record.target)
    assert_retreats_to(record, at(-6, 0))
  end)

  it("lets a squirrel roam", function()
    local record = spawn_busy_squirrel()
    record.roam_step = 4

    start_roam(record)

    assert.equal("roam", record.mode)
    assert.is_nil(record.intent)
    assert.is_nil(record.target)
    assert.equal(5, record.roam_step)
    assert_walks_to(record, record.destination --[[@as MapPosition.struct]], 0.8)
    assert.is_nil(record.blocking_until_tick)
    assert.equal(constants.names.squirrel, record.entity.name)
    assert.equal(STASH_ID, record.stash_id)
    assert_left_the_belt(record)
    assert_no_focus(record)
  end)

  it("lets a squirrel of an old save roam, which has no roam step yet", function()
    local record = spawn_squirrel(at(0, 0), at(-6, 0))
    record.roam_step = nil

    modes.start_roam(record, record.entity, TICK, nil)

    assert.equal("roam", record.mode)
    assert.equal(1, record.roam_step)
    assert.is_not_nil(record.destination)
  end)

  it("lets a squirrel approach a target", function()
    local record, belt = spawn_busy_squirrel()
    local target = target_ops.serialize_target(belt, "belt", "iron-plate", 1) --[[@as SquirrelTarget]]

    modes.start_target_run(record, record.entity, target, "inspect", TICK)

    assert.equal("approach", record.mode)
    assert.equal("inspect", record.intent)
    assert.equal(target, record.target)
    assert_walks_to(record, belt.position, 0.8, belt)
    assert.is_nil(record.blocking_until_tick)
    assert.equal(constants.names.squirrel, record.entity.name)
    assert.equal(STASH_ID, record.stash_id)
    assert_left_the_belt(record)
    assert_no_focus(record)
  end)

  it("does not let a squirrel come as close to a chest as to a belt", function()
    local record = spawn_squirrel(at(0, 0), at(-6, 0))
    local chest = place("wooden-chest", at(5, 0))

    local target = target_ops.serialize_target(chest, "chest", "iron-plate", 1) --[[@as SquirrelTarget]]
    modes.start_target_run(record, record.entity, target, "steal", TICK)

    assert_walks_to(record, chest.position, 1.6, chest)
  end)
end)

describe("squirrels.modes roam destination", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  -- The search for a free place moves a destination to the center of a tile.
  local TILE_SHIFT = 0.75

  -- The squirrel stands 8 tiles west of its home, and its focus is even farther west.
  ---@param state SquirrelState
  ---@param report RegionReport?
  ---@return SquirrelRecord
  ---@return LuaEntity
  local function roam_away_from_home(state, report)
    local record = spawn_squirrel(at(0, 0), at(8, 0))
    record.state = state
    local belt = place("transport-belt", at(-9, 0))
    start_roam(record, report, target_ops.serialize_target(belt, "belt", "iron-plate", 1), "inspect")
    return record, belt
  end

  ---@param expected number
  ---@param record SquirrelRecord
  local function assert_distance_from_home(expected, record)
    local distance = math2d.position.distance(record.home_position, record.destination --[[@as MapPosition.struct]])
    assert.is_true(math.abs(distance - expected) <= TILE_SHIFT)
  end

  it("is towards the focus of an excursion, which the squirrel remembers", function()
    local record, belt = roam_away_from_home("agitated")

    assert.equal("roam", record.mode)
    assert.equal(belt, record.excursion_target.entity)
    assert.equal("inspect", record.excursion_intent)
    assert.is_true(record.destination.x < at(-3, 0).x)
    assert_walks_to(record, record.destination --[[@as MapPosition.struct]], 0.8)
  end)

  it("stays close to home for a calm squirrel", function()
    assert_distance_from_home(6.5, (roam_away_from_home("calm")))
  end)

  it("is farther from home when the habitat pressure is high", function()
    assert_distance_from_home(9.5, (roam_away_from_home("calm", ({habitat_pressure = 90}) --[[@as RegionReport]])))
  end)

  it("is a free place", function()
    local record = spawn_squirrel(at(0, 0), at(0, 0))
    start_roam(record)
    local blocked = record.destination --[[@as MapPosition.struct]]
    place("stone-wall", blocked)

    -- The same step again.
    record.roam_step = record.roam_step --[[@as integer]] - 1
    start_roam(record)

    local destination = record.destination --[[@as MapPosition.struct]]
    assert.is_true(math2d.position.distance(blocked, destination) >= 0.5)
    assert_walks_to(record, destination, 0.8)
  end)
end)

describe("squirrels.modes in the game loop", function()
  local player_position ---@type MapPosition

  before_each(function()
    scene.set_up(BELT_ORIGIN)
    player_position = game.players[1].position
  end)

  after_each(function()
    scene.tear_down()
    game.players[1].teleport(player_position, surface())
  end)

  it("lets calm squirrels linger in idle mode for longer stretches", function()
    scene.spawn_forest(18, BELT_ORIGIN)
    game.players[1].teleport(BELT_ORIGIN, surface())
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y + 6)

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_move_timeout + constants.squirrel_decision_interval + (constants.squirrel_update_interval * 2)
    )

    local before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(before)
    assert.equal("idle", before.mode)

    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", 60 * 6)

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(after)
    assert.equal("idle", after.mode)
  end)
end)
