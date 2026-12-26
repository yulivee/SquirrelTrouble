-- Behavioral tests for scripts/squirrels/intent.lua: how far a squirrel goes and looks in each
-- state, and what it may do with a target.

local constants = require("scripts.constants")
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
    assert.is_true(belt.get_transport_line(1).insert_at(0.25, {name = "iron-plate", count = 1}))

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
    assert.is_true(belt.get_transport_line(1).insert_at(0.25, {name = "iron-plate", count = 1}))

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

  it("lets belts become steal targets before chest scavenging unlocks", function()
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
    assert.is_true(belt.get_transport_line(1).insert_at(0.25, {name = "iron-plate", count = 1}))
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
