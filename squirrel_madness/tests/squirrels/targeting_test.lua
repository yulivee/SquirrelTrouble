-- Behavioral tests for scripts/squirrels/targeting.lua. Installs the submodule
-- with controllable stubs and lets a real squirrel arrive at real belts, chests,
-- and feeders on a roam: what it commits to, and when it gives up.

local constants = require("scripts.constants")
local position_ops = require("scripts.squirrels.position")
local regions = require("scripts.regions.module")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")
local targeting_module = require("scripts.squirrels.targeting")

local TARGET = {x = 5400.5, y = 5200.5}
local FIELD_RADIUS = 10
local TICK = 100000

local squirrel ---@type LuaEntity?
local targeting ---@type table<string, function>
local theft_available
local theft_check
local started_run ---@type table?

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

  theft_available = true
  theft_check = nil
  started_run = nil

  targeting = targeting_module.install({
    CHEST_TYPES = {container = true, ["logistic-container"] = true},
    get_target_cooldowns = storage_ops.get_target_cooldowns,
    theft_is_available = function(record, tick)
      theft_check = {record = record, tick = tick}
      return theft_available
    end,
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
  assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.5, {name = item_name, count = 1}))
  return belt
end

local function place_filled(name, item_name, count, position)
  local container = place(name, position)
  local inventory = container.get_inventory(defines.inventory.chest)
  assert.equal(count, inventory.insert({name = item_name, count = count}))
  return container, inventory
end

-- A squirrel that roams towards a target which it saw from far away.
local function roaming_to(entity, target_type, item_name, intent)
  local coord = regions.position_to_region_coord(TARGET)
  return {
    squirrel_id = 10,
    surface_index = surface().index,
    region_x = coord.x,
    region_y = coord.y,
    mode = "roam",
    excursion_target = target_ops.serialize_target(entity, target_type, item_name, 1),
    excursion_intent = intent
  }
end

local function forget_run()
  theft_check = nil
  started_run = nil
end

local function assert_commits(record, expected)
  local tick = expected.tick or TICK
  forget_run()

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

  -- A calm squirrel eats from a feeder without a theft check.
  if expected.intent ~= "feed" then
    assert.is_not_nil(theft_check)
    assert.equal(record, theft_check.record)
    assert.equal(tick, theft_check.tick)
  end
end

local function assert_gives_up(record)
  started_run = nil

  assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))

  assert.is_nil(started_run)
  assert.is_nil(record.excursion_target)
  assert.is_nil(record.excursion_intent)
end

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
    theft_available = false
    local belt = place_belt("iron-plate")
    local record = roaming_to(belt, "belt", "iron-plate", "steal")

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
    assert.is_true(belt.get_transport_line(defines.transport_line.right_line).insert_at(0.5, {name = "copper-plate", count = 1}))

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

  it("raids a chest although a stocked feeder is near", function()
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
    -- The hint suggests comparing focus with itself.
    ---@diagnostic disable-next-line: preferred-local-alias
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

    targeting.note_target_cooldown(belt, TICK)
    expected.tick = TICK + constants.squirrel_target_cooldown
    assert_commits(record, expected)

    assert_gives_up(record)
  end)

  it("while the target is on cooldown, also before it arrives", function()
    local belt, record = arrive_at_belt()
    assert.is_true(squirrel.teleport(at(1.5, 0)))
    assert.is_false(targeting.maybe_commit_roam_target(record, squirrel, TICK))
    assert.is_not_nil(record.excursion_target)

    targeting.note_target_cooldown(belt, TICK)

    assert_gives_up(record)
  end)

  it("when the belt is empty", function()
    local belt, record, expected = arrive_at_belt()
    assert_commits(record, expected)

    belt.get_transport_line(defines.transport_line.left_line).clear()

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

  it("when the habitat pressure is too low to raid the chest", function()
    local _, record, expected = arrive_at_chest()
    assert_commits(record, expected)

    set_habitat_pressure(constants.squirrel_chest_pressure_threshold - 1)

    assert_gives_up(record)
  end)
end)
