-- How a theft from a belt or a chest ends: the target or its item is gone, a feeder now protects
-- it, the squirrel carries a full stack, or the chest theft is complete.
-- tests/milestone4_test.lua covers thefts from the first decision to the stash.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")

local BELT_ORIGIN = scene.BELT_ORIGIN
local TICK = constants.squirrel_update_interval * 10000
local BELT_POSITION = {x = BELT_ORIGIN.x + 8.5, y = BELT_ORIGIN.y + 0.5}
local surface = scene.surface

local player_position
local last_cleanup_tick
local squirrel_id
local record

local function place(name, position)
  local entity = scene.track_entity(surface().create_entity({name = name, position = position, force = "player"}))
  assert.is_not_nil(entity)
  return entity
end

local function place_belt(item_count)
  local belt = place("transport-belt", BELT_POSITION)
  for slot = 1, item_count do
    assert.is_true(belt.get_transport_line(1).insert_at((slot - 1) * 0.25, {name = "iron-plate", count = 1}))
  end
  return belt
end

local function belt_count(belt)
  return belt.get_transport_line(1).get_item_count("iron-plate")
end

local function carry(count)
  record.carrying = {name = "iron-plate", count = count, quality = "normal"}
end

local function grab_from_belt()
  assert.is_table(squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK))
end

-- Puts the squirrel at its target. With the next on_tick it does the next step of the theft.
local function start_theft(mode, target)
  record.mode = mode
  record.intent = "steal"
  record.target = target
  record.action_due_tick = TICK
  record.blocking_until_tick = TICK + constants.squirrel_belt_block_duration
end

local function assert_went_home_without_theft()
  assert.equal("roam", record.mode)
  assert.is_nil(record.target)
  assert.is_nil(record.carrying)
  assert.is_true(cooldowns.theft_is_available(record, TICK))
end

describe("theft", function()
  before_each(function()
    scene.set_up()
    player_position = game.players[1].position
    last_cleanup_tick = storage.squirrel_last_cleanup_tick
    game.players[1].teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    squirrel_id = squirrels.debug_spawn_squirrel(surface().index, BELT_ORIGIN, TICK)
    record = storage.squirrels[squirrel_id]
    assert.is_not_nil(record)
  end)

  after_each(function()
    scene.tear_down()
    game.players[1].teleport(player_position, surface())
    storage.squirrel_last_cleanup_tick = last_cleanup_tick
  end)

  it("from a belt ends when the squirrel carries a full stack, and starts no new wait", function()
    local belt = place_belt(4)
    carry(prototypes.item["iron-plate"].stack_size - 3)

    grab_from_belt()

    assert.equal(1, belt_count(belt))
    assert.equal(prototypes.item["iron-plate"].stack_size, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
    -- The wait began with the first grab of this theft.
    assert.is_true(cooldowns.theft_is_available(record, TICK))
  end)

  it("from a belt takes nothing when the squirrel already carries a full stack", function()
    local belt = place_belt(4)
    carry(prototypes.item["iron-plate"].stack_size)

    grab_from_belt()

    assert.equal(4, belt_count(belt))
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
  end)

  it("from a belt ends with the loot when a stocked feeder now protects the belt", function()
    local belt = place_belt(4)
    local feeder = place(constants.names.feeder, {x = BELT_POSITION.x, y = BELT_POSITION.y + 4})
    assert.equal(constants.stocked_feeder_threshold, feeder.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))
    carry(1)

    grab_from_belt()

    assert.equal(4, belt_count(belt))
    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)

  it("from a belt ends when the belt is gone", function()
    local belt = place_belt(1)
    start_theft("blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    belt.destroy()

    squirrels.on_tick(TICK)

    assert_went_home_without_theft()
  end)

  it("from a belt ends with the loot when the belt is gone", function()
    local belt = place_belt(1)
    start_theft("blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    carry(1)
    belt.destroy()

    squirrels.on_tick(TICK)

    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)

  it("from a belt ends when the item left the belt before the first grab", function()
    local belt = place_belt(0)

    start_theft("blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    squirrels.on_tick(TICK)

    assert_went_home_without_theft()
  end)

  it("from a chest ends when the item left the chest before the squirrel arrived", function()
    local chest = place("wooden-chest", BELT_POSITION)
    assert.equal(5, chest.insert({name = "wood", count = 5}))

    start_theft("approach", target_ops.serialize_target(chest, "chest", "iron-plate", 1))
    squirrels.on_tick(TICK)

    assert_went_home_without_theft()
    assert.equal(5, chest.get_item_count("wood"))
    assert.is_falsy(cooldowns.target_is_on_cooldown(chest, TICK))
  end)

  it("from a chest puts the chest on cooldown and makes the squirrel wait", function()
    local chest = place("wooden-chest", BELT_POSITION)
    assert.equal(5, chest.insert({name = "iron-plate", count = 5}))
    start_theft("approach", target_ops.serialize_target(chest, "chest", "iron-plate", 3))

    squirrels.on_tick(TICK)

    assert.equal(3, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(chest, TICK))
    assert.is_false(cooldowns.theft_is_available(record, TICK))
  end)
end)
