-- Behavioral tests for scripts/squirrels/excursion.lua. A real squirrel arrives at real belts,
-- chests, and feeders on a roam: what it commits to, and when it gives up.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local excursion = require("scripts.squirrels.excursion")
local field = require("tests.squirrels.field")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")

local TICK = field.TICK
local at = field.at
local place = field.place
local place_filled = field.place_filled
local set_habitat_pressure = field.set_habitat_pressure
local surface = field.surface

local squirrel

local function set_up()
  field.set_up()

  -- Close enough to count as arrived.
  squirrel = surface().create_entity({name = constants.names.squirrel, position = at(1.3, 0), force = "neutral"})
  assert.is_not_nil(squirrel)
end

local function place_belt(item_name)
  local belt = place("transport-belt")
  assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = item_name, count = 1}))
  return belt
end

-- A squirrel that roams towards a target which it saw from far away. It may steal again from TICK on.
local function roaming_to(entity, target_type, item_name, intent)
  local coord = regions.position_to_region_coord(field.CENTER)
  return {
    squirrel_id = 10,
    surface_index = surface().index,
    region_x = coord.x,
    region_y = coord.y,
    mode = "roam",
    last_action_tick = TICK - constants.squirrel_action_cooldown,
    excursion_target = target_ops.serialize_target(entity, target_type, item_name, 1),
    excursion_intent = intent
  }
end

local function assert_commits(record, expected)
  local tick = expected.tick or TICK
  local target, intent = excursion.target_on_arrival(record, squirrel, tick)

  assert.is_not_nil(target)
  assert.equal(expected.entity, target.entity)
  assert.equal(expected.target_type, target.target_type)
  assert.equal(expected.item_name, target.item_name)
  assert.equal(expected.count, target.count)
  assert.equal(expected.intent, intent)
end

local function assert_gives_up(record)
  assert.is_nil(excursion.target_on_arrival(record, squirrel, TICK))

  assert.is_nil(record.excursion_target)
  assert.is_nil(record.excursion_intent)
end

describe("squirrels.excursion focus", function()
  it("is a copy of the target", function()
    local target = {
      target_type = "belt", item_name = "iron-plate", count = 2, position = {x = 1, y = 2}, unit_number = 3, name = "transport-belt"
    }
    local record = {}

    excursion.set_excursion_focus(record, target, "steal")

    assert.same(target, record.excursion_target)
    assert.equal("steal", record.excursion_intent)
    target.position.x = 9
    assert.equal(1, record.excursion_target.position.x)
  end)

  it("goes away without a target", function()
    local record = {excursion_target = {target_type = "belt"}, excursion_intent = "steal"}

    excursion.set_excursion_focus(record, nil, "inspect")

    assert.same({}, record)
  end)
end)

describe("squirrels.excursion arrival on a roam", function()
  before_each(set_up)
  after_each(field.tear_down)

  it("commits to stealing what the belt carries now", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local belt = place_belt("iron-plate")
    local record = roaming_to(belt, "belt", "copper-plate", "steal")

    assert_commits(record, {entity = belt, target_type = "belt", item_name = "iron-plate", count = 1, intent = "steal"})
    assert.equal("mischievous", record.state)
  end)

  it("only inspects the belt when it may not steal yet", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local belt = place_belt("iron-plate")
    local record = roaming_to(belt, "belt", "iron-plate", "steal")
    record.last_action_tick = record.last_action_tick + 1

    assert_commits(record, {entity = belt, target_type = "belt", item_name = "iron-plate", count = 1, intent = "inspect"})
  end)

  it("commits to at most one stack from a chest", function()
    set_habitat_pressure(constants.squirrel_chest_pressure_threshold)
    local stack_size = prototypes.item["iron-gear-wheel"].stack_size
    local chest = place_filled("wooden-chest", "iron-gear-wheel", stack_size + 50)
    local record = roaming_to(chest, "chest", "iron-gear-wheel", "steal")

    assert_commits(record, {
      entity = chest, target_type = "chest", item_name = "iron-gear-wheel", count = stack_size, intent = "steal"
    })
  end)

  -- Iron and copper plates are equally desirable, so only the focus decides.
  it("prefers the item on the belt that it set out for", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local belt = place_belt("iron-plate")
    assert.is_true(belt.get_transport_line(2).insert_at(0.5, {name = "copper-plate", count = 1}))

    for _, item_name in ipairs({"iron-plate", "copper-plate"}) do
      assert_commits(roaming_to(belt, "belt", item_name, "steal"), {
        entity = belt, target_type = "belt", item_name = item_name, count = 1, intent = "steal"
      })
    end
  end)

  it("prefers the item in the chest that it set out for", function()
    set_habitat_pressure(constants.squirrel_chest_pressure_threshold)
    local chest, inventory = place_filled("wooden-chest", "iron-plate", 5)
    assert.equal(5, inventory.insert({name = "copper-plate", count = 5}))

    for _, item_name in ipairs({"iron-plate", "copper-plate"}) do
      assert_commits(roaming_to(chest, "chest", item_name, "steal"), {
        entity = chest, target_type = "chest", item_name = item_name, count = 5, intent = "steal"
      })
    end
  end)

  it("steals from a chest although a stocked feeder is near", function()
    set_habitat_pressure(constants.squirrel_chest_pressure_threshold)
    local chest = place_filled("wooden-chest", "iron-gear-wheel", 5)
    place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold, at(-5, 0))
    local record = roaming_to(chest, "chest", "iron-gear-wheel", "steal")

    assert_commits(record, {
      entity = chest, target_type = "chest", item_name = "iron-gear-wheel", count = 5, intent = "steal"
    })
  end)

  it("commits to eating one nut from a stocked feeder", function()
    set_habitat_pressure(0)
    local feeder = place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold)
    local record = roaming_to(feeder, "feeder", constants.names.nut, "feed")

    assert_commits(record, {
      entity = feeder, target_type = "feeder", item_name = constants.names.nut, count = 1, intent = "feed"
    })
    assert.equal("calm", record.state)
  end)

  it("keeps its focus while it has not arrived yet", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local record = roaming_to(place_belt("iron-plate"), "belt", "iron-plate", "steal")
    local focus = record.excursion_target
    assert.is_true(squirrel.teleport(at(1.5, 0)))

    assert.is_nil(excursion.target_on_arrival(record, squirrel, TICK))

    assert.equal(focus, record.excursion_target)
    assert.equal("steal", record.excursion_intent)
  end)

  it("does not commit when it does something other than roam", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local record = roaming_to(place_belt("iron-plate"), "belt", "iron-plate", "steal")
    record.mode = "retreat"

    assert.is_nil(excursion.target_on_arrival(record, squirrel, TICK))
  end)
end)

-- Each test first commits, and then changes only the one condition that makes the squirrel give up.
describe("squirrels.excursion gives up on arrival", function()
  before_each(set_up)
  after_each(field.tear_down)

  local function arrive_at_belt()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local belt = place_belt("iron-plate")
    local expected = {entity = belt, target_type = "belt", item_name = "iron-plate", count = 1, intent = "steal"}
    return belt, roaming_to(belt, "belt", "iron-plate", "steal"), expected
  end

  local function arrive_at_chest()
    set_habitat_pressure(constants.squirrel_chest_pressure_threshold)
    local chest, inventory = place_filled("wooden-chest", "iron-gear-wheel", 5)
    local expected = {entity = chest, target_type = "chest", item_name = "iron-gear-wheel", count = 5, intent = "steal"}
    return inventory, roaming_to(chest, "chest", "iron-gear-wheel", "steal"), expected
  end

  it("when the target is gone", function()
    local belt, record, expected = arrive_at_belt()
    assert_commits(record, expected)

    belt.destroy()

    assert_gives_up(record)
  end)

  it("while the target is on cooldown", function()
    local belt, record, expected = arrive_at_belt()
    assert_commits(record, expected)

    cooldowns.note_target_cooldown(belt, TICK)
    expected.tick = TICK + constants.squirrel_target_cooldown
    assert_commits(record, expected)

    assert_gives_up(record)
  end)

  it("while the target is on cooldown, also before it arrives", function()
    local belt, record = arrive_at_belt()
    assert.is_true(squirrel.teleport(at(1.5, 0)))
    assert.is_nil(excursion.target_on_arrival(record, squirrel, TICK))
    assert.is_not_nil(record.excursion_target)

    cooldowns.note_target_cooldown(belt, TICK)

    assert_gives_up(record)
  end)

  it("when the belt is empty", function()
    local belt, record, expected = arrive_at_belt()
    assert_commits(record, expected)

    belt.get_transport_line(1).clear()

    assert_gives_up(record)
  end)

  it("when the chest is empty", function()
    local inventory, record, expected = arrive_at_chest()
    assert_commits(record, expected)

    inventory.clear()

    assert_gives_up(record)
  end)

  it("when the feeder is empty", function()
    set_habitat_pressure(0)
    local feeder, inventory = place_filled(constants.names.feeder, constants.names.nut, 1)
    local record = roaming_to(feeder, "feeder", constants.names.nut, "feed")
    assert_commits(record, {
      entity = feeder, target_type = "feeder", item_name = constants.names.nut, count = 1, intent = "feed"
    })

    inventory.clear()

    assert_gives_up(record)
  end)

  it("when a stocked feeder protects the belt", function()
    local _, record, expected = arrive_at_belt()
    local almost_stocked = constants.stocked_feeder_threshold - 1
    local _, inventory = place_filled(constants.names.feeder, constants.names.nut, almost_stocked, at(-5, 0))
    assert_commits(record, expected)

    assert.equal(1, inventory.insert({name = constants.names.nut, count = 1}))

    assert_gives_up(record)
  end)

  it("when the habitat pressure is too low to steal from the chest", function()
    local _, record, expected = arrive_at_chest()
    assert_commits(record, expected)

    set_habitat_pressure(constants.squirrel_chest_pressure_threshold - 1)

    assert_gives_up(record)
  end)
end)

describe("squirrels.excursion in the game loop", function()
  local LOOP_TICK = constants.squirrel_update_interval * 10000
  local BELT_ORIGIN = scene.BELT_ORIGIN
  local player_position
  local last_cleanup_tick

  before_each(function()
    scene.set_up()
    player_position = game.players[1].position
    last_cleanup_tick = storage.squirrel_last_cleanup_tick
    game.players[1].teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
  end)

  after_each(function()
    scene.tear_down()
    game.players[1].teleport(player_position, surface())
    storage.squirrel_last_cleanup_tick = last_cleanup_tick
  end)

  -- The belt is outside the local search radius of a calm or curious squirrel, but close enough for an excursion.
  it("makes an idle squirrel roam towards a belt that it sees from far away", function()
    local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, BELT_ORIGIN, LOOP_TICK)
    local record = storage.squirrels[squirrel_id]
    local home = record.home_position
    local belt = scene.track_entity(place("transport-belt", {x = home.x + 16, y = home.y}))
    assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = "iron-plate", count = 1}))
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
    local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, BELT_ORIGIN, LOOP_TICK)
    local record = storage.squirrels[squirrel_id]
    local belt = scene.track_entity(place("transport-belt", {x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}))
    assert.is_true(record.entity.teleport({x = belt.position.x + 1, y = belt.position.y}))
    assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = "iron-plate", count = 1}))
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
