-- Behavioral tests for scripts/squirrels/targeting.lua. In the first group, a squirrel in a
-- forest searches for a target. The other groups install the submodule with controllable
-- stubs and let a real squirrel arrive at real belts, chests, and feeders on a roam: what
-- it commits to, and when it gives up.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local position_ops = require("scripts.squirrels.position")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")
local targeting_module = require("scripts.squirrels.targeting")

local TARGET = {x = 5400.5, y = 5200.5}
local FIELD_RADIUS = 10
local TICK = 100000

local squirrel
local targeting
local started_run

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function at(dx, dy)
  return {x = TARGET.x + dx, y = TARGET.y + dy}
end

local function clear_field()
  local corner, opposite = at(-FIELD_RADIUS, -FIELD_RADIUS), at(FIELD_RADIUS, FIELD_RADIUS)
  for _, entity in ipairs(surface().find_entities({corner, opposite})) do
    entity.destroy()
  end
end

local function reset_storage()
  storage.regions = {}
  storage.squirrel_region_activity = {}
  storage.squirrel_target_cooldowns = {}
end

local function set_habitat_pressure(pressure)
  local coord = regions.position_to_region_coord(TARGET)
  storage.regions[surface().index] = {
    [storage_ops.region_key(coord.x, coord.y)] = {habitat_pressure = pressure}
  }
end

local function set_up()
  reset_storage()
  surface().request_to_generate_chunks(TARGET, 1)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for dx = -FIELD_RADIUS, FIELD_RADIUS do
    for dy = -FIELD_RADIUS, FIELD_RADIUS do
      tiles[#tiles + 1] = {name = "grass-1", position = at(dx, dy)}
    end
  end
  surface().set_tiles(tiles, true)
  clear_field()

  -- Close enough to count as arrived.
  squirrel = surface().create_entity({name = constants.names.squirrel, position = at(1.3, 0), force = "neutral"})
  assert.is_not_nil(squirrel)

  started_run = nil

  targeting = targeting_module.install({
    start_target_run = function(record, entity, target, intent, tick)
      started_run = {record = record, entity = entity, target = target, intent = intent, tick = tick}
    end,
    reached_position = position_ops.reached_position,
    set_excursion_focus = function(record, target, intent)
      record.excursion_target = target
      record.excursion_intent = intent
    end
  })
end

local function tear_down()
  clear_field()
  reset_storage()
end

local function place(name, position)
  local entity = surface().create_entity({name = name, position = position or TARGET, force = "player"})
  assert.is_not_nil(entity)
  return entity
end

local function place_belt(item_name)
  local belt = place("transport-belt")
  assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = item_name, count = 1}))
  return belt
end

local function place_filled(name, item_name, count, position)
  local container = place(name, position)
  local inventory = container.get_inventory(defines.inventory.chest)
  assert.equal(count, inventory.insert({name = item_name, count = count}))
  return container, inventory
end

-- A squirrel that roams towards a target which it saw from far away. It may steal again from TICK on.
local function roaming_to(entity, target_type, item_name, intent)
  local coord = regions.position_to_region_coord(TARGET)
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
  started_run = nil

  assert.is_true(targeting.maybe_commit_roam_target(record, squirrel, tick))

  assert.is_not_nil(started_run)
  assert.equal(record, started_run.record)
  assert.equal(squirrel, started_run.entity)
  assert.equal(expected.entity, started_run.target.entity)
  assert.equal(expected.target_type, started_run.target.target_type)
  assert.equal(expected.item_name, started_run.target.item_name)
  assert.equal(expected.count, started_run.target.count)
  assert.equal(expected.intent, started_run.intent)
  assert.equal(tick, started_run.tick)
end

local function assert_gives_up(record)
  started_run = nil

  assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))

  assert.is_nil(started_run)
  assert.is_nil(record.excursion_target)
  assert.is_nil(record.excursion_intent)
end

describe("squirrels.targeting search", function()
  local BELT_ORIGIN = scene.BELT_ORIGIN
  local spawn_forest = scene.spawn_forest
  local track_entity = scene.track_entity

  before_each(scene.set_up)
  after_each(scene.tear_down)

  it("makes stocked feeders outrank nearby calm belt sitting", function()
    spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))
    local feeder = track_entity(surface().create_entity({
      name = constants.names.feeder,
      position = {x = BELT_ORIGIN.x + 9, y = BELT_ORIGIN.y + 2},
      force = game.forces.player
    }))

    assert.is_number(squirrel_id)
    assert.is_not_nil(belt)
    assert.is_not_nil(feeder)
    assert.is_true(belt.get_transport_line(1).insert_at(0.25, {name = "iron-plate", count = 1}))

    local inventory = feeder.get_inventory(defines.inventory.chest)
    assert.is_not_nil(inventory)
    assert.equal(constants.stocked_feeder_threshold, inventory.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.equal("calm", target.state)
    assert.is_table(target.local_target)
    assert.equal("feeder", target.local_target.target_type)
    assert.equal("feed", target.local_intent)
    assert.is_table(target.chosen_target)
    assert.equal("feeder", target.chosen_target.target_type)
  end)

  it("uses excursion targets when interesting belts are outside the squirrel's immediate local radius", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = BELT_ORIGIN.x + 18, y = BELT_ORIGIN.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))

    assert.is_number(squirrel_id)
    assert.is_not_nil(belt)
    assert.is_true(belt.get_transport_line(1).insert_at(0.25, {name = "iron-plate", count = 1}))

    regions.note_tree_loss(surface().index, trees[1].position, 1, game.tick)
    trees[1].destroy()

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.equal("curious", target.state)
    assert.is_nil(target.local_target)
    assert.is_table(target.excursion_target)
    assert.equal("belt", target.excursion_target.target_type)
    assert.equal("inspect", target.excursion_intent)
    assert.is_table(target.chosen_target)
    assert.equal("belt", target.chosen_target.target_type)
  end)
end)

describe("squirrels.targeting arrival on a roam", function()
  before_each(set_up)
  after_each(tear_down)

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

    assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))

    assert.is_nil(started_run)
    assert.equal(focus, record.excursion_target)
    assert.equal("steal", record.excursion_intent)
  end)

  it("does not commit when it does something other than roam", function()
    set_habitat_pressure(constants.squirrel_mischief_pressure)
    local record = roaming_to(place_belt("iron-plate"), "belt", "iron-plate", "steal")
    record.mode = "retreat"

    assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))

    assert.is_nil(started_run)
  end)
end)

-- Each test first commits, and then changes only the one condition that makes the squirrel give up.
describe("squirrels.targeting gives up on arrival", function()
  before_each(set_up)
  after_each(tear_down)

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
    assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))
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

-- The squirrel stands at its home, 1.3 tiles east of the center of the field.
describe("squirrels.targeting search among several targets", function()
  before_each(set_up)
  after_each(tear_down)

  local HIGH = constants.squirrel_chest_pressure_threshold

  local function resident()
    local coord = regions.position_to_region_coord(TARGET)
    return {
      surface_index = surface().index,
      region_x = coord.x,
      region_y = coord.y,
      home_position = at(0, 0),
      last_action_tick = TICK - constants.squirrel_action_cooldown
    }
  end

  local function belt_at(dx, dy, item_name)
    local belt = place("transport-belt", at(dx, dy))
    if item_name then
      assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = item_name, count = 1}))
    end
    return belt
  end

  local function local_target(record, state, pressure)
    return targeting.find_local_target(record, state, {habitat_pressure = pressure or 0}, TICK, at(0, 0))
  end

  it("prefers the closest belt, then the next one while the first is on cooldown", function()
    local far, near = belt_at(-6, 0), belt_at(3, 0)
    assert.equal(near, local_target(resident(), "calm").entity)

    cooldowns.note_target_cooldown(near, TICK)

    assert.equal(far, local_target(resident(), "calm").entity)
  end)

  it("does not look at a belt that a stocked feeder protects", function()
    belt_at(3, 0)
    local _, inventory = place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold, at(-5, 0))
    cooldowns.note_target_cooldown(inventory.entity_owner, TICK)

    assert.is_nil(local_target(resident(), "calm"))
  end)

  it("looks in a circle around itself, and farther away only for an excursion", function()
    local belt = belt_at(9, 9)
    local record = resident()

    assert.is_nil(local_target(record, "calm"))
    local target, intent = targeting.find_excursion_target(record, "calm", {habitat_pressure = 0}, TICK, at(0, 0))

    assert.equal(belt, target.entity)
    assert.equal("inspect", intent)
  end)

  it("leaves a target alone that is too far from its home", function()
    belt_at(3, 0)
    local record = resident()
    -- A calm squirrel goes at most 6.5 + 12 tiles from home.
    record.home_position = at(3 - 18.4, 0)
    assert.is_not_nil(local_target(record, "calm"))

    record.home_position = at(3 - 18.6, 0)
    assert.is_nil(local_target(record, "calm"))
    assert.is_nil(targeting.find_excursion_target(record, "calm", {habitat_pressure = 0}, TICK, at(0, 0)))
  end)

  -- One nut does not make the feeder stocked, so the feeder protects no belt here.
  it("goes to the closer one of a belt and a feeder, but on an excursion it prefers the feeder", function()
    local belt = belt_at(-1, 0)
    local far_feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(-8, 8))
    local record = resident()

    assert.equal(belt, local_target(record, "calm").entity)
    assert.equal(far_feeder, targeting.find_excursion_target(record, "calm", {habitat_pressure = 0}, TICK, at(0, 0)).entity)

    belt.destroy()
    belt_at(-7, -7)
    local near_feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(4, 0))

    assert.equal(near_feeder, local_target(record, "calm").entity)
  end)

  it("prefers a farther belt with the item that it stole last", function()
    belt_at(3, 0, "iron-plate")
    local copper = belt_at(-6, 0, "copper-plate")
    local record = resident()
    record.last_loot_name = "copper-plate"

    assert.equal(copper, local_target(record, "calm").entity)
  end)

  it("steals from a chest that holds something, and passes by an empty one", function()
    place("wooden-chest", at(2, 0))
    local chest = place_filled("wooden-chest", "iron-plate", 5, at(-4, 0))

    local target, intent = local_target(resident(), "agitated", HIGH)

    assert.equal(chest, target.entity)
    assert.equal("chest", target.target_type)
    assert.equal(5, target.count)
    assert.equal("steal", intent)
  end)

  it("moves on to the closest belt near it that still has the item it steals", function()
    belt_at(1, 0, "copper-plate")
    local near, far = belt_at(3, 0, "iron-plate"), belt_at(-6, 0, "iron-plate")
    belt_at(9, 0, "iron-plate")

    local function next_belt()
      local target = targeting.find_nearby_belt_target(resident(), "agitated", {habitat_pressure = HIGH}, TICK, at(0, 0), "iron-plate", "normal")
      return target and target.entity
    end

    assert.equal(near, next_belt())
    cooldowns.note_target_cooldown(near, TICK)
    assert.equal(far, next_belt())
    cooldowns.note_target_cooldown(far, TICK)
    assert.is_nil(next_belt())
  end)

  it("steals from chests only within 40 tiles of its home, but from belts farther away", function()
    local chest = place_filled("wooden-chest", "iron-plate", 5, at(-4, 0))
    local record = resident()
    record.home_position = at(-4 - 39, 0)
    assert.equal(chest, local_target(record, "agitated", HIGH).entity)

    record.home_position = at(-4 - 41, 0)
    assert.is_nil(local_target(record, "agitated", HIGH))

    local belt = belt_at(-4, 2, "iron-plate")
    assert.equal(belt, local_target(record, "agitated", HIGH).entity)
  end)

  it("moves on to no belt that is too far from its home", function()
    belt_at(3, 0, "iron-plate")
    local record = resident()

    local function next_belt()
      return targeting.find_nearby_belt_target(record, "agitated", {habitat_pressure = 0}, TICK, at(0, 0), "iron-plate", "normal")
    end

    -- An agitated squirrel goes at most 36 + 8 tiles from home for the next belt.
    record.home_position = at(3 - 43, 0)
    assert.is_not_nil(next_belt())
    record.home_position = at(3 - 45, 0)
    assert.is_nil(next_belt())
  end)

  it("moves on to no belt that a stocked feeder protects", function()
    belt_at(3, 0, "iron-plate")
    place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold, at(-5, 0))

    assert.is_nil(targeting.find_nearby_belt_target(
      resident(), "agitated", {habitat_pressure = HIGH}, TICK, at(0, 0), "iron-plate", "normal"
    ))
  end)
end)
