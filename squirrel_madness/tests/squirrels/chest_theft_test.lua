-- Behavioral tests for scripts/squirrels/chest_theft.lua.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")
local theft_scene = require("tests.squirrels.theft_scene")

local BELT_POSITION = theft_scene.BELT_POSITION
local CHEST_ORIGIN = scene.CHEST_ORIGIN
local TICK = theft_scene.TICK
local assert_went_home_without_theft = theft_scene.assert_went_home_without_theft
local fell_trees = theft_scene.fell_trees
local place = theft_scene.place
local run_real_ticks = theft_scene.run_real_ticks
local spawn_forest = scene.spawn_forest
local square_area = theft_scene.square_area
local start_theft = theft_scene.start_theft
local surface = scene.surface
local track_entity = scene.track_entity

local function player()
  return game.players[1]
end

describe("squirrels.chest_theft of one squirrel at a chest", function()
  local record

  before_each(function()
    theft_scene.set_up()
    local _
    _, record = theft_scene.spawn_squirrel()
  end)

  after_each(theft_scene.tear_down)

  it("ends when the item left the chest before the squirrel arrived", function()
    local chest = place("wooden-chest", BELT_POSITION)
    assert.equal(5, chest.insert({name = "wood", count = 5}))

    start_theft(record, "approach", target_ops.serialize_target(chest, "chest", "iron-plate", 1))
    squirrels.on_tick(TICK)

    assert_went_home_without_theft(record)
    assert.equal(5, chest.get_item_count("wood"))
    assert.is_falsy(cooldowns.target_is_on_cooldown(chest, TICK))
  end)

  it("puts the chest on cooldown and makes the squirrel wait", function()
    local chest = place("wooden-chest", BELT_POSITION)
    assert.equal(5, chest.insert({name = "iron-plate", count = 5}))
    start_theft(record, "approach", target_ops.serialize_target(chest, "chest", "iron-plate", 3))

    squirrels.on_tick(TICK)

    assert.equal(3, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(chest, TICK))
    assert.is_false(cooldowns.theft_is_available(record, TICK))
  end)
end)

describe("squirrels.chest_theft in the game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  it("rate-limits chest theft per squirrel and per region", function()
    -- One chest per squirrel, at the same distance, so that both arrive together.
    for _, offset in ipairs({{x = -8, y = -4}, {x = 10, y = 6}}) do
      local chest = track_entity(surface().create_entity({
        name = "wooden-chest",
        position = {x = CHEST_ORIGIN.x + offset.x, y = CHEST_ORIGIN.y + offset.y},
        force = game.forces.player
      }))
      chest.insert({name = "iron-gear-wheel", count = 80})
    end
    theft_scene.spawn_pressured_pair(CHEST_ORIGIN)
    theft_scene.expect_rate_limited_thefts()
  end)

  local function start_chest_scenario(trees_to_fell, on_finished, quality)
    local trees = spawn_forest(18, CHEST_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)
    player().teleport({x = CHEST_ORIGIN.x - 12, y = CHEST_ORIGIN.y}, surface())
    local chest = track_entity(surface().create_entity({
      name = "wooden-chest",
      position = {x = CHEST_ORIGIN.x + 8, y = CHEST_ORIGIN.y - 4},
      force = game.forces.player
    }))
    local inventory = chest.get_inventory(defines.inventory.chest)
    assert.equal(80, inventory.insert({name = "iron-gear-wheel", count = 80, quality = quality}))
    fell_trees(trees, trees_to_fell)

    run_real_ticks(function()
      on_finished(inventory.get_item_count("iron-gear-wheel"))
    end)
  end

  it("leaves chests alone while the habitat pressure is low", function()
    start_chest_scenario(0, function(remaining)
      assert.equal(80, remaining)
    end)
  end)

  it("steals from a chest under high habitat pressure and stashes the loot", function()
    start_chest_scenario(8, function(remaining)
      assert.equal(0, remaining)
      assert.equal(80, theft_scene.stolen_total(CHEST_ORIGIN, "iron-gear-wheel"))
    end)
  end)

  it("keeps the quality of loot from a chest until it is in the stash", function()
    local quality = "quality-unknown"
    start_chest_scenario(8, function()
      local stashed = 0
      for _, stash in ipairs(surface().find_entities_filtered({area = square_area(CHEST_ORIGIN, 64), name = constants.names.stash})) do
        stashed = stashed + stash.get_inventory(defines.inventory.chest).get_item_count({name = "iron-gear-wheel", quality = quality})
      end
      assert.equal(80, stashed)
    end, quality)
  end)
end)
