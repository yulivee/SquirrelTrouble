-- Behavioral tests for scripts/squirrels/decisions.lua: what a squirrel does when it is idle, when it
-- arrives, and when its time is over. The tests of the other files cover the actions in detail.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local decisions = require("scripts.squirrels.decisions")
local excursion = require("scripts.squirrels.excursion")
local field = require("tests.squirrels.field")
local flee = require("scripts.squirrels.flee")
local math2d = require("math2d")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local stash_ops = require("scripts.squirrels.stash")
local target_ops = require("scripts.squirrels.target")
local theft_scene = require("tests.squirrels.theft_scene")

local HOME = field.at(-6, 0)
local TICK = field.TICK
local at = field.at

local function spawn_squirrel()
  return field.spawn_squirrel(at(0, 0), HOME)
end

---@param position MapPosition
---@return LuaEntity
local function place_belt(position)
  local belt = field.place("transport-belt", position)
  for index = 1, 3 do
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(index * 0.25, {name = "iron-plate", count = 1}))
  end
  return belt
end

---@param record SquirrelRecord
---@param tick integer?
local function update(record, tick)
  decisions.update_squirrel(record, record.entity, tick or TICK)
end

---@param record SquirrelRecord
local function assert_went_home(record)
  assert.equal("roam", record.mode)
  assert.is_nil(record.target)
  assert.same(HOME, record.destination)
end

describe("squirrels.decisions of an idle squirrel", function()
  before_each(function()
    field.set_up()
    field.set_habitat_pressure(0)
  end)
  after_each(field.tear_down)

  ---@param record SquirrelRecord
  local function decide(record)
    decisions.process_idle_decision(record, record.entity, TICK)
  end

  it("lets it flee while its fear lasts, even with cargo", function()
    local record = spawn_squirrel()
    record.fear_until_tick = TICK + 1
    record.fear_position = at(3, 0)
    record.carrying = {name = "iron-plate", count = 1}

    decide(record)

    assert.equal("flee", record.mode)
    assert.is_true(record.destination.x < at(0, 0).x)
  end)

  it("lets it retreat with its cargo, even when a target is near", function()
    place_belt(at(3, 0))
    local record = spawn_squirrel()
    record.carrying = {name = "iron-plate", count = 1}

    decide(record)

    assert.equal("retreat", record.mode)
  end)

  it("lets it approach a target near the place where it stands, not near its home", function()
    local belt = place_belt(at(8, 0))
    local record = field.spawn_squirrel(at(6, 0), at(-9, 0))
    record.state = "agitated"

    decide(record)

    assert.equal("calm", record.state)
    assert.equal("approach", record.mode)
    assert.equal("inspect", record.intent)
    assert.equal(belt, record.target.entity)
  end)

  it("lets it roam without a focus when there is no target", function()
    local record = spawn_squirrel()

    decide(record)

    assert.equal("roam", record.mode)
    assert.is_not_nil(record.destination)
    assert.is_nil(record.excursion_target)
    assert.is_nil(record.excursion_intent)
  end)
end)

describe("squirrels.decisions of a squirrel that waits or walks", function()
  before_each(function()
    field.set_up()
    field.set_habitat_pressure(0)
  end)
  after_each(field.tear_down)

  ---@param record SquirrelRecord
  ---@param mode SquirrelMode
  ---@param destination MapPosition
  local function walk(record, mode, destination)
    record.mode = mode
    record.destination = destination --[[@as MapPosition.struct]]
    record.arrival_distance = 0.8
    record.action_due_tick = TICK + 100
    movement_ops.move_entity(record.entity, destination)
  end

  ---@param target_type SquirrelTargetType
  ---@param entity LuaEntity
  ---@param intent SquirrelIntent
  ---@return SquirrelRecord
  local function approach(target_type, entity, intent)
    local record = spawn_squirrel()
    walk(record, "approach", entity.position)
    record.intent = intent
    record.target = target_ops.serialize_target(entity, target_type, "iron-plate", 3)
    return record
  end

  ---@param record SquirrelRecord
  local function arrive(record)
    assert.is_true(record.entity.teleport(record.destination --[[@as MapPosition.struct]]))
    update(record)
  end

  it("lets an idle squirrel wait until its next decision", function()
    local record = spawn_squirrel()
    record.next_decision_tick = TICK

    update(record, TICK - 1)
    assert.equal("idle", record.mode)

    update(record, TICK)
    assert.equal("roam", record.mode)
  end)

  it("lets a roaming squirrel rest at its destination", function()
    local record = spawn_squirrel()
    walk(record, "roam", at(3, 0))

    update(record)
    assert.equal("roam", record.mode)

    arrive(record)
    assert.equal("idle", record.mode)
  end)

  it("lets a roaming squirrel rest when its time is over", function()
    local record = spawn_squirrel()
    walk(record, "roam", at(3, 0))

    update(record, TICK + 99)
    assert.equal("roam", record.mode)

    update(record, TICK + 100)
    assert.equal("idle", record.mode)
  end)

  it("lets a squirrel sit down when it arrives at a belt", function()
    local belt = place_belt(at(3, 0))
    local record = approach("belt", belt, "inspect")

    update(record)
    assert.equal("approach", record.mode)

    arrive(record)
    assert.equal("blocking", record.mode)
    assert.equal("inspect", record.intent)
    assert.equal(belt, record.belt_ride.belt.entity)
  end)

  it("lets a squirrel act at its target when the time for the walk is over", function()
    local belt = place_belt(at(3, 0))
    local record = approach("belt", belt, "inspect")

    update(record, TICK + 99)
    assert.equal("approach", record.mode)

    update(record, TICK + 100)
    assert.equal("blocking", record.mode)
  end)

  it("lets a squirrel visit the feeder when it arrives there", function()
    local feeder = field.place_filled(constants.names.feeder, constants.names.nut, 5, at(3, 0))
    local record = approach("feeder", feeder, "feed")

    arrive(record)

    assert.equal("blocking", record.mode)
    assert.equal("feed", record.intent)
    assert.equal(feeder, record.target.entity)
  end)

  it("lets a squirrel steal when it arrives at a chest", function()
    local chest, inventory = field.place_filled("wooden-chest", "iron-plate", 5, at(3, 0))
    local record = approach("chest", chest, "steal")

    arrive(record)

    assert.equal("retreat", record.mode)
    assert.equal(3, record.carrying.count)
    assert.equal(2, inventory.get_item_count("iron-plate"))
  end)

  it("lets a squirrel look at a chest for one second when it does not steal", function()
    local chest, inventory = field.place_filled("wooden-chest", "iron-plate", 5, at(3, 0))
    local record = approach("chest", chest, "inspect")

    arrive(record)
    assert.equal("inspect", record.mode)
    assert.is_nil(record.destination)
    assert.is_nil(record.arrival_distance)
    assert.equal(defines.command.stop, record.entity.commandable.command.type)

    update(record, TICK + 59)
    assert.equal("inspect", record.mode)

    update(record, TICK + 60)
    assert.equal("idle", record.mode)
    assert.equal(5, inventory.get_item_count("iron-plate"))
  end)

  it("sends a squirrel home when its target is gone", function()
    local belt = place_belt(at(3, 0))
    local record = approach("belt", belt, "inspect")
    belt.destroy()

    arrive(record)

    assert_went_home(record)
  end)

  it("sends a squirrel home from a target that it can do nothing with", function()
    local stash = field.place(constants.names.stash, at(3, 0))
    local record = approach("stash", stash, "steal")

    arrive(record)

    assert_went_home(record)
  end)
end)

describe("squirrels.decisions of a squirrel at its target", function()
  before_each(function()
    field.set_up()
    field.set_habitat_pressure(0)
  end)
  after_each(field.tear_down)

  ---@param target_type SquirrelTargetType
  ---@param entity LuaEntity
  ---@param intent SquirrelIntent?
  ---@return SquirrelRecord
  local function sit_at(target_type, entity, intent)
    local record = spawn_squirrel()
    record.mode = "blocking"
    record.intent = intent
    record.target = target_ops.serialize_target(entity, target_type, "iron-plate", 1)
    record.feeder_nibbles_remaining = 1
    record.blocking_until_tick = TICK + 500
    record.action_due_tick = TICK
    return record
  end

  it("lets it do nothing until its next action is due", function()
    local record = sit_at("belt", place_belt(at(0, 0)), "steal")

    update(record, TICK - 1)

    assert.equal("blocking", record.mode)
    assert.is_nil(record.carrying)
  end)

  it("ends its inspection of a belt", function()
    local belt = place_belt(at(0, 0))
    local record = sit_at("belt", belt, "inspect")

    update(record)

    assert_went_home(record)
    assert.is_nil(record.carrying)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
  end)

  it("lets it eat at a feeder", function()
    local feeder, inventory = field.place_filled(constants.names.feeder, constants.names.nut, 5, at(1, 0))
    local record = sit_at("feeder", feeder, "feed")

    update(record)

    assert.equal(4, inventory.get_item_count(constants.names.nut))
    assert_went_home(record)
  end)

  ---@param intent SquirrelIntent?
  local function assert_steals_with_intent(intent)
    local record = sit_at("belt", place_belt(at(0, 0)), intent)

    update(record)

    assert.equal(3, record.carrying.count)
  end

  it("lets it steal from a belt", function()
    assert_steals_with_intent("steal")
  end)

  it("lets it steal from a belt when it has no intent", function()
    assert_steals_with_intent(nil)
  end)
end)

describe("squirrels.decisions of a squirrel that retreats", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  local function retreat()
    local record = spawn_squirrel()
    record.carrying = {name = "iron-plate", count = 3}
    modes.start_retreat(record, record.entity, TICK - 1)
    return record
  end

  it("sends it home after it has put its cargo into the stash", function()
    local record = retreat()
    local stash = record.target.entity ---@type LuaEntity
    assert.is_true(record.entity.teleport(record.destination --[[@as MapPosition.struct]]))

    update(record)

    assert.is_nil(record.carrying)
    assert.equal(3, stash.get_inventory(defines.inventory.chest).get_item_count("iron-plate"))
    assert_went_home(record)
  end)

  ---@param stash LuaEntity
  ---@return integer
  local function stashed_plates(stash)
    return stash.get_inventory(defines.inventory.chest).get_item_count("iron-plate")
  end

  ---@param position MapPosition
  ---@return integer
  local function plates_on_ground(position)
    local total = 0
    for _, item in ipairs(field.surface().find_entities_filtered({name = "item-on-ground", position = position, radius = 2})) do
      if item.stack.name == "iron-plate" then
        total = total + item.stack.count
      end
    end
    return total
  end

  it("lets it drop its cargo when its time is over far away from the stash", function()
    local record = retreat()
    local stash = record.target.entity

    update(record, record.action_due_tick - 1)
    assert.equal("retreat", record.mode)
    assert.equal(3, record.carrying.count)

    update(record, record.action_due_tick)

    assert.equal(0, stashed_plates(stash))
    assert.is_nil(record.carrying)
    assert.equal(3, plates_on_ground(at(0, 0)))
    assert_went_home(record)
  end)

  it("lets it use the stash from as far away as the game ends its walk", function()
    local record = retreat()
    local stash = record.target.entity
    assert.is_true(record.entity.teleport({x = stash.position.x + 1, y = stash.position.y --[[@as number]]}))

    update(record)

    assert.equal(3, stashed_plates(stash))
    assert_went_home(record)
  end)

  it("lets it walk on to another stash when its stash is full", function()
    local record = retreat()
    local full_stash = record.target.entity
    full_stash.get_inventory(defines.inventory.chest).insert({name = "copper-plate", count = 10000})
    local other_stash = field.place(constants.names.stash, at(8, 0))
    stash_ops.register_stash(other_stash, record.region_x, record.region_y)
    assert.is_true(record.entity.teleport(record.destination --[[@as MapPosition.struct]]))

    update(record)

    assert.equal("retreat", record.mode)
    assert.equal(3, record.carrying.count)
    assert.equal(0, stashed_plates(other_stash))
    assert.same(other_stash.position, record.destination)
  end)

  it("lets it rest with its cargo when no stash can take it", function()
    local record = retreat()
    assert.is_true(record.entity.teleport(record.destination --[[@as MapPosition.struct]]))
    -- There is no stash on a surface that does not exist.
    record.surface_index = 9999

    update(record)

    assert.equal("idle", record.mode)
    assert.equal(3, record.carrying.count)
  end)
end)

describe("squirrels.decisions of a fleeing squirrel", function()
  local record ---@type SquirrelRecord

  before_each(function()
    field.set_up()
    field.set_habitat_pressure(0)
  end)
  after_each(field.tear_down)

  local function spawn_fleeing_squirrel()
    record = spawn_squirrel()
    record.fear_until_tick = TICK + 1000
    record.fear_position = at(-5, 0)
    flee.start_flee(record, record.entity, TICK, record.fear_position)
    -- Only the tests of the due tick wait for it.
    record.action_due_tick = TICK + 500
  end

  -- With each step of its flight, the squirrel counts one more.
  ---@param tick integer
  ---@return boolean
  local function takes_step(tick)
    local steps = record.roam_step
    decisions.update_fleeing_squirrel(record, record.entity, tick)
    assert.equal("flee", record.mode)
    -- The update may have changed the record.
    ---@diagnostic disable-next-line: preferred-local-alias
    return record.roam_step == steps + 1
  end

  it("lets it decide again as soon as its fear is over", function()
    spawn_fleeing_squirrel()
    record.fear_until_tick = TICK + 2

    assert.is_false(takes_step(TICK + 1))

    decisions.update_fleeing_squirrel(record, record.entity, TICK + 2)
    assert.equal("roam", record.mode)
  end)

  it("lets it take the next step when it arrives", function()
    spawn_fleeing_squirrel()
    assert.is_false(takes_step(TICK + 1))
    assert.is_true(math2d.position.distance(record.entity.position, record.destination --[[@as MapPosition.struct]]) > 1)

    assert.is_true(record.entity.teleport(record.destination --[[@as MapPosition.struct]]))
    assert.is_true(takes_step(TICK + 1))
  end)

  it("lets it take the next step when the step is due", function()
    spawn_fleeing_squirrel()
    record.action_due_tick = TICK + 5

    assert.is_false(takes_step(TICK + 4))
    assert.is_true(takes_step(TICK + 5))
  end)

  it("lets it take the next step when it is stuck", function()
    spawn_fleeing_squirrel()

    assert.is_false(takes_step(TICK + constants.squirrel_flee_stuck_ticks - 1))
    assert.is_true(takes_step(TICK + constants.squirrel_flee_stuck_ticks))
  end)

  it("leaves it to the update of the flight", function()
    spawn_fleeing_squirrel()
    record.action_due_tick = TICK
    local steps = record.roam_step

    update(record)

    assert.equal("flee", record.mode)
    -- The update may have changed the record.
    ---@diagnostic disable-next-line: preferred-local-alias
    assert.equal(steps, record.roam_step)
  end)

  it("does not touch a squirrel that does not flee", function()
    spawn_fleeing_squirrel()
    record.mode = "roam"
    record.action_due_tick = TICK
    local destination = record.destination

    decisions.update_fleeing_squirrel(record, record.entity, TICK + 100)

    assert.equal("roam", record.mode)
    -- The update may have changed the record.
    ---@diagnostic disable-next-line: preferred-local-alias
    assert.equal(destination, record.destination)
  end)
end)

describe("squirrels.decisions in the game loop", function()
  local LOOP_TICK = theft_scene.TICK

  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  -- The belt is outside the local search radius of a calm or curious squirrel, but close enough for an excursion.
  it("makes an idle squirrel roam towards a belt that it sees from far away", function()
    local _, record = theft_scene.spawn_squirrel()
    local home = record.home_position
    local belt = theft_scene.place("transport-belt", {x = home.x + 16, y = home.y})
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.5, {name = "iron-plate", count = 1}))
    record.mode = "idle"
    record.next_decision_tick = LOOP_TICK

    squirrels.on_tick(LOOP_TICK)

    assert.equal("roam", record.mode)
    assert.is_not_nil(record.excursion_target)
    assert.equal(belt, record.excursion_target.entity)
    assert.equal("iron-plate", record.excursion_target.item_name)
    assert.equal("inspect", record.excursion_intent)
    assert.is_true(record.destination.x > home.x)
  end)

  it("makes a roaming squirrel approach the belt that it set out for", function()
    local _, record = theft_scene.spawn_squirrel()
    local belt = theft_scene.place("transport-belt", {x = scene.BELT_ORIGIN.x + 8, y = scene.BELT_ORIGIN.y})
    assert.is_true(record.entity.teleport({x = belt.position.x + 1, y = belt.position.y --[[@as number]]}))
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.5, {name = "iron-plate", count = 1}))
    record.mode = "roam"
    record.action_due_tick = LOOP_TICK + 1
    excursion.set_excursion_focus(record, target_ops.serialize_target(belt, "belt", "iron-plate", 1), "inspect")

    squirrels.on_tick(LOOP_TICK)

    assert.equal("approach", record.mode)
    assert.equal("inspect", record.intent)
    assert.equal(belt, record.target.entity)
    assert.equal(LOOP_TICK + constants.squirrel_move_timeout, record.action_due_tick)
    assert.is_nil(record.excursion_target)
  end)
end)
