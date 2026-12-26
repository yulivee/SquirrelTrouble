-- Behavioral tests for scripts/squirrels/item_choice.lua: how desirable an item is,
-- and which item a squirrel takes from a belt, chest, or feeder.

local constants = require("scripts.constants")
local item_choice = require("scripts.squirrels.item_choice")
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

describe("squirrels.item_choice rules", function()
  local BELT_POSITION = {x = BELT_ORIGIN.x + 0.5, y = BELT_ORIGIN.y + 0.5}

  before_each(scene.set_up)
  after_each(scene.tear_down)

  local function place(name)
    local entity = track_entity(surface().create_entity({name = name, position = BELT_POSITION, force = "player"}))
    assert.is_not_nil(entity)
    return entity
  end

  local function place_belt(item_names)
    local belt = place("transport-belt")
    for line_index, item_name in ipairs(item_names) do
      assert.is_true(belt.get_transport_line(line_index).insert_at(0.5, {name = item_name, count = 1}))
    end
    return belt
  end

  it("adds up a bonus for each thing that squirrels like about an item", function()
    for item_name, expected in pairs({
      ["stone-brick"] = 5 + 5,
      ["raw-fish"] = 5 + 75 + 5,
      [constants.names.nut] = 5 + 75 + 5,
      ["automation-science-pack"] = 5 + 60 + 30 + 10,
      ["electronic-circuit"] = 5 + 45 + 10,
      ["speed-module"] = 5 + 45 + 2.5,
      ["steel-plate"] = 5 + 25 + 5,
      ["copper-plate"] = 5 + 25 + 5,
      ["iron-gear-wheel"] = 5 + 25 + 20 + 5,
      ["iron-stick"] = 5 + 25 + 20 + 5,
      ["wood"] = 5 + 20 + 15 + 5,
      ["coal"] = 5 + 20 + 15 + 2.5
    }) do
      assert.equal(expected, item_choice.item_desirability(item_name), item_name)
    end
  end)

  it("takes the most desirable item from a belt and remembers its line", function()
    local target = item_choice.choose_item(place_belt({"stone-brick", "automation-science-pack"}), "belt")

    assert.equal("automation-science-pack", target.item_name)
    assert.equal(2, target.line_index)
    assert.equal(1, target.count)
  end)

  it("takes a much more desirable item instead of the preferred one", function()
    local belt = place_belt({"automation-science-pack", "stone-brick"})

    assert.equal("automation-science-pack", item_choice.choose_item(belt, "belt", "stone-brick").item_name)
  end)

  it("offers an empty belt only to a squirrel that wants to sit", function()
    local belt = place_belt({})

    assert.is_nil(item_choice.choose_item(belt, "belt", nil, nil, false))
    local target = item_choice.choose_item(belt, "belt", nil, nil, true)
    assert.equal(belt, target.entity)
    assert.is_nil(target.item_name)
  end)

  it("takes the most desirable item from a chest", function()
    local chest = place("wooden-chest")
    chest.insert({name = "stone-brick", count = 9})
    chest.insert({name = "automation-science-pack", count = 3})
    chest.insert({name = "wood", count = 7})

    local target = item_choice.choose_item(chest, "chest")

    assert.equal("automation-science-pack", target.item_name)
    assert.equal(3, target.count)
  end)

  it("treats neither a feeder nor a belt as a chest", function()
    local feeder = place(constants.names.feeder)
    assert.equal(5, feeder.insert({name = constants.names.nut, count = 5}))
    assert.is_nil(item_choice.choose_item(feeder, "chest"))
    feeder.destroy()

    assert.is_nil(item_choice.choose_item(place_belt({"wood"}), "chest"))
  end)

  it("treats a chest neither as a feeder nor as a belt", function()
    local chest = place("wooden-chest")
    assert.equal(5, chest.insert({name = constants.names.nut, count = 5}))

    assert.is_nil(item_choice.choose_item(chest, "feeder"))
    assert.is_nil(item_choice.choose_item(chest, "belt", nil, nil, true))
  end)
end)
