-- Behavioral tests for scripts/squirrels/intent.lua: how far a squirrel goes and looks in each
-- state, and what it may do with a target.

local constants = require("scripts.constants")
local field = require("tests.squirrels.field")
local intent = require("scripts.squirrels.intent")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local CHEST_ORIGIN = scene.CHEST_ORIGIN
local fill_region_with_forest = scene.fill_region_with_forest
local spawn_forest = scene.spawn_forest
local surface = scene.surface
local track_entity = scene.track_entity

describe("squirrels.intent", function()
  before_each(scene.set_up)
  after_each(scene.tear_down)

  it("lets calm squirrels inspect nearby belts in healthy forest-edge areas", function()
    spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))

    assert.is_number(squirrel_id)
    assert.is_not_nil(belt)
    assert.is_true(belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0.25, {name = "iron-plate", count = 1}))

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.equal("calm", target.state)
    assert.is_table(target.local_target)
    assert.equal("belt", target.local_target.target_type)
    assert.equal("inspect", target.local_intent)
    assert.is_table(target.chosen_target)
    assert.equal("belt", target.chosen_target.target_type)
  end)

  it("lets curious squirrels inspect nearby belts once they have ranged to the forest edge", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))

    assert.is_number(squirrel_id)
    assert.is_not_nil(belt)
    assert.is_true(belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0.25, {name = "iron-plate", count = 1}))

    regions.note_tree_loss(surface().index, trees[1].position, 1, game.tick)
    trees[1].destroy()

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.equal("curious", target.state)
    assert.is_table(target.local_target)
    assert.equal("belt", target.local_target.target_type)
    assert.equal("inspect", target.local_intent)
    assert.is_table(target.chosen_target)
    assert.equal("belt", target.chosen_target.target_type)
  end)

  it("lets belts become steal targets before chest theft unlocks", function()
    local coord = regions.position_to_region_coord(CHEST_ORIGIN)
    local trees = fill_region_with_forest(coord.x, coord.y, 8)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = CHEST_ORIGIN.x + 6, y = CHEST_ORIGIN.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))
    local chest = track_entity(surface().create_entity({
      name = "wooden-chest",
      position = {x = CHEST_ORIGIN.x + 8, y = CHEST_ORIGIN.y},
      force = game.forces.player
    }))
    local inventory = chest.get_inventory(defines.inventory.chest)
    local report

    assert.is_not_nil(belt)
    assert.is_true(belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0.25, {name = "iron-plate", count = 1}))
    inventory.insert({name = "iron-gear-wheel", count = 80})

    for index = 1, #trees do
      regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
      trees[index].destroy()
      report = regions.get_region_report_at_position(surface(), CHEST_ORIGIN, {fresh = true})

      if
        report.habitat_pressure >= constants.squirrel_mischief_pressure
        and report.habitat_pressure < constants.squirrel_chest_pressure_threshold
      then
        break
      end
    end

    assert.is_not_nil(report)
    assert.is_true(report.habitat_pressure >= constants.squirrel_mischief_pressure)
    assert.is_true(report.habitat_pressure < constants.squirrel_chest_pressure_threshold)
    assert.equal("mischievous", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y))

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.is_table(target.local_target)
    assert.equal("belt", target.local_target.target_type)
    assert.equal("steal", target.local_intent)
    assert.equal("belt", target.chosen_target.target_type)
  end)
end)

describe("squirrels.intent rules", function()
  local MANY = constants.squirrel_chest_pressure_threshold
  local FEW = MANY - 1

  it("lets a squirrel go farther from home and look farther the more upset it is", function()
    for state, expected in pairs({
      calm = {wander = 6.5, look = 12},
      curious = {wander = 12, look = 14},
      mischievous = {wander = 24, look = 18},
      agitated = {wander = 36, look = 22},
      grieving = {wander = 42, look = 26}
    }) do
      assert.equal(expected.wander, intent.state_wander_distance(state, nil), state)
      assert.equal(expected.look, intent.state_local_target_radius(state), state)
    end
  end)

  it("adds up to 6 tiles to the wander distance under habitat pressure", function()
    assert.equal(6.5 + 2, intent.state_wander_distance("calm", field.report(60)))
    assert.equal(6.5 + 6, intent.state_wander_distance("calm", field.report(210)))
  end)

  -- Each row: state, target type, habitat pressure, theft available, expected intent.
  for _, row in ipairs({
    {"calm", "feeder", 0, true, "feed"},
    {"grieving", "feeder", MANY, true, "feed"},
    {"calm", "belt", MANY, true, "inspect"},
    {"curious", "belt", MANY, true, "inspect"},
    {"calm", "chest", MANY, true, nil},
    {"curious", "chest", MANY, true, nil},
    {"agitated", "belt", 0, true, "steal"},
    {"grieving", "belt", 0, true, "steal"},
    {"mischievous", "chest", MANY, true, "steal"},
    {"grieving", "chest", MANY + 10, true, "steal"},
    {"grieving", "chest", FEW, true, nil},
    {"grieving", "belt", MANY, false, "inspect"},
    {"grieving", "chest", MANY, false, nil}
  }) do
    local state, target_type, pressure, theft_available, expected = row[1], row[2], row[3], row[4], row[5]
    it(("answers %s for a %s squirrel at a %s with pressure %d%s"):format(
      expected or "nothing", state, target_type, pressure, theft_available and "" or " while theft must wait"
    ), function()
      assert.equal(expected, intent.local_target_intent(state, field.report(pressure), target_type, theft_available))
    end)
  end
end)
