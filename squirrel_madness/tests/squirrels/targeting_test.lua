-- Behavioral tests for scripts/squirrels/targeting.lua. In the first group, a squirrel in a
-- forest searches for a target. In the second group, a squirrel in a forest picks a target by
-- itself while the game runs. In the third group, it chooses among several real belts, chests,
-- and feeders on an empty field.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local field = require("tests.squirrels.field")
local regions = require("scripts.regions.module")
local scene = require("tests.scene")
local targeting = require("scripts.squirrels.targeting")
local theft_scene = require("tests.squirrels.theft_scene")

local TICK = field.TICK
local at = field.at
local place = field.place
local place_filled = field.place_filled
local surface = field.surface

describe("squirrels.targeting search", function()
  local BELT_ORIGIN = theft_scene.BELT_ORIGIN
  local spawn_forest = scene.spawn_forest
  local track_entity = scene.track_entity

  before_each(function()
    scene.set_up(BELT_ORIGIN)
  end)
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
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.25, {name = "iron-plate", count = 1}))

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
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.25, {name = "iron-plate", count = 1}))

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

describe("squirrels.targeting in the game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  ---@param item_name string
  ---@param position MapPosition
  ---@return LuaEntity
  local function place_belt_with(item_name, position)
    local belt = theft_scene.place("transport-belt", position)
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.5, {name = item_name, count = 1}))
    return belt
  end

  it("sends a squirrel to science packs, not to stone bricks that are one tile closer", function()
    scene.spawn_forest(18, theft_scene.BELT_ORIGIN)
    local _, record = theft_scene.spawn_squirrel()
    -- It decides at the next update, before other squirrels come and use the belts.
    record.next_decision_tick = game.tick
    local start = record.entity.position
    place_belt_with("stone-brick", {x = start.x --[[@as number]], y = start.y - 3})
    local science = place_belt_with("automation-science-pack", {x = start.x --[[@as number]], y = start.y - 4})

    async(2 * constants.squirrel_update_interval)
    on_tick(function()
      if record.mode ~= "approach" then
        return
      end

      assert.equal(science, record.target.entity)
      done()
    end)
  end)
end)

-- The squirrel stands at its home, the center of the field.
describe("squirrels.targeting search among several targets", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  local HIGH = constants.squirrel_chest_pressure_threshold

  local function resident()
    local coord = regions.position_to_region_coord(field.CENTER)
    return {
      surface_index = surface().index,
      region_x = coord.x,
      region_y = coord.y,
      home_position = at(0, 0),
      last_action_tick = TICK - constants.squirrel_action_cooldown
    } --[[@as SquirrelRecord]]
  end

  ---@param dx number
  ---@param dy number
  ---@param item_name string?
  ---@return LuaEntity
  local function belt_at(dx, dy, item_name)
    local belt = place("transport-belt", at(dx, dy))
    if item_name then
      assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at(0.5, {name = item_name, count = 1}))
    end
    return belt
  end

  ---@param record SquirrelRecord
  ---@param state SquirrelState
  ---@param pressure number?
  ---@return SquirrelTarget?
  ---@return SquirrelIntent?
  local function local_target(record, state, pressure)
    return targeting.find_local_target(record, state, field.report(pressure or 0), TICK, at(0, 0))
  end

  it("prefers the closest belt, then the next one while the first is on cooldown", function()
    local far, near = belt_at(-6, 0), belt_at(3, 0)
    assert.equal(near, local_target(resident(), "calm").entity)

    cooldowns.note_target_cooldown(near, TICK)

    assert.equal(far, local_target(resident(), "calm").entity)
  end)

  for _, end_type in ipairs({"input", "output"}) do
    it("sits on no underground belt, but takes items from it when it sits beside it: " .. end_type, function()
      local underground = surface().create_entity({name = "underground-belt", type = end_type, position = at(3, 0), force = "player"})
      ---@cast underground -?
      assert.is_true(underground.get_transport_line(defines.transport_line.left_line).insert_at_back({name = "iron-plate", count = 1}))

      assert.is_nil(local_target(resident(), "calm"))
      assert.is_nil(local_target(resident(), "agitated", HIGH))
      assert.is_nil(targeting.find_excursion_target(resident(), "agitated", field.report(HIGH), TICK, at(0, 0)))

      ---@param dx number
      ---@return SquirrelTarget?
      local function next_target_from(dx)
        return targeting.find_nearby_belt_target(resident(), "agitated", field.report(HIGH), TICK, at(dx, 0), "iron-plate", "normal")
      end
      -- The far end of the belt beside it, and the near end of the belt after that.
      assert.equal(underground, next_target_from(1.52).entity)
      assert.is_nil(next_target_from(1.48))
    end)
  end

  it("does not look at a belt that a stocked feeder protects", function()
    belt_at(3, 0)
    local _, inventory = place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold, at(-5, 0))
    cooldowns.note_target_cooldown(inventory.entity_owner --[[@as LuaEntity]], TICK)

    assert.is_nil(local_target(resident(), "calm"))
  end)

  it("looks in a circle around itself, and farther away only for an excursion", function()
    local belt = belt_at(9, 9)
    local record = resident()

    assert.is_nil(local_target(record, "calm"))
    local target, intent = targeting.find_excursion_target(record, "calm", field.report(0), TICK, at(0, 0))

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
    assert.is_nil(targeting.find_excursion_target(record, "calm", field.report(0), TICK, at(0, 0)))
  end)

  -- One nut does not make the feeder stocked, so the feeder protects no belt here.
  it("goes to the closer one of a belt and a feeder, but on an excursion it prefers the feeder", function()
    local belt = belt_at(-1, 0, "automation-science-pack")
    local far_feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(-8, 8))
    local record = resident()

    assert.equal(belt, local_target(record, "calm").entity)
    assert.equal(far_feeder, targeting.find_excursion_target(record, "calm", field.report(0), TICK, at(0, 0)).entity)

    belt.destroy()
    belt_at(-10, -6, "automation-science-pack")
    local near_feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(1, 0))

    assert.equal(near_feeder, local_target(record, "calm").entity)
  end)

  it("prefers a farther feeder with a nut to an empty belt", function()
    belt_at(-1, 0)
    local feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(-8, 8))

    assert.equal(feeder, local_target(resident(), "calm").entity)
  end)

  it("prefers a farther belt with any item to an empty belt", function()
    belt_at(1, 0)
    local bricks = belt_at(-6, 0, "stone-brick")

    assert.equal(bricks, local_target(resident(), "calm").entity)
  end)

  it("prefers a farther chest with science packs to a belt with iron plates", function()
    belt_at(1, 0, "iron-plate")
    local chest = place_filled("wooden-chest", "automation-science-pack", 5, at(-9, 0))

    assert.equal(chest, local_target(resident(), "agitated", HIGH).entity)
  end)

  it("prefers a feeder to science packs on a belt, and accepts a longer way to it under habitat pressure", function()
    local belt = belt_at(1, 0, "automation-science-pack")
    local feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(-1, 0))
    assert.equal(feeder, local_target(resident(), "agitated").entity)

    feeder.destroy()
    local far_feeder = place_filled(constants.names.feeder, constants.names.nut, 1, at(-9, -9))
    assert.equal(belt, local_target(resident(), "agitated").entity)
    assert.equal(far_feeder, local_target(resident(), "agitated", HIGH).entity)
  end)

  it("counts the bonus for the item that it stole last only once", function()
    belt_at(3, 0, "copper-plate")
    local gears = belt_at(-3, 0, "iron-gear-wheel")
    local record = resident()
    record.last_loot_name = "copper-plate"

    assert.equal(gears, local_target(record, "calm").entity)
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
      local target = targeting.find_nearby_belt_target(resident(), "agitated", field.report(HIGH), TICK, at(0, 0), "iron-plate", "normal")
      return target and target.entity
    end

    assert.equal(near, next_belt())
    cooldowns.note_target_cooldown(near, TICK)
    assert.equal(far, next_belt())
    cooldowns.note_target_cooldown(far, TICK)
    assert.is_nil(next_belt())
  end)

  it("moves on to a splitter", function()
    local splitter = place("splitter", at(3, 0))
    assert.is_true(splitter.get_transport_line(defines.transport_line.left_line).insert_at_back({name = "iron-plate", count = 1}))

    local target = targeting.find_nearby_belt_target(resident(), "agitated", field.report(HIGH), TICK, at(0, 0), "iron-plate", "normal")

    assert.equal(splitter, target.entity)
  end)

  it("remembers on which line of the next belt the item lies", function()
    local belt = belt_at(3, 0)
    assert.is_true(belt.get_transport_line(2 --[[@as defines.transport_line]]).insert_at(0.5, {name = "iron-plate", count = 1}))

    local target = targeting.find_nearby_belt_target(resident(), "agitated", field.report(HIGH), TICK, at(0, 0), "iron-plate", "normal")

    assert.equal(belt, target.entity)
    assert.equal(2, target.line_index)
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
      return targeting.find_nearby_belt_target(record, "agitated", field.report(0), TICK, at(0, 0), "iron-plate", "normal")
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
      resident(), "agitated", field.report(HIGH), TICK, at(0, 0), "iron-plate", "normal"
    ))
  end)
end)
