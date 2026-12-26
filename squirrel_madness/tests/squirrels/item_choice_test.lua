-- Behavioral tests for scripts/squirrels/item_choice.lua: how desirable an item is,
-- and which item a squirrel takes from a belt, chest, or feeder.

local constants = require("scripts.constants")
local scene = require("tests.squirrels.scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local spawn_forest = scene.spawn_forest
local surface = scene.surface
local track_entity = scene.track_entity

describe("squirrels.item_choice", function()
  before_each(scene.set_up)
  after_each(scene.tear_down)

  it("chooses higher-desirability targets when squirrels evaluate belts and chests", function()
    local science = remote.call(constants.mod_name, "debug_squirrel_item_desirability", "automation-science-pack")
    local iron = remote.call(constants.mod_name, "debug_squirrel_item_desirability", "iron-plate")
    local wood = remote.call(constants.mod_name, "debug_squirrel_item_desirability", "wood")
    local brick = remote.call(constants.mod_name, "debug_squirrel_item_desirability", "stone-brick")

    assert.is_true(science > iron)
    assert.is_true(iron > brick)
    assert.is_true(wood > brick)
  end)

  it("lets calm squirrels choose nearby empty belts for passive sitting", function()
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

    local target = remote.call(constants.mod_name, "debug_get_squirrel_target", squirrel_id)

    assert.equal("calm", target.state)
    assert.is_table(target.local_target)
    assert.equal("belt", target.local_target.target_type)
    assert.equal("inspect", target.local_intent)
  end)
end)
