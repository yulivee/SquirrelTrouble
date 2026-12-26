-- Behavioral tests for scripts/squirrels/belt_theft.lua: how a squirrel sits on a belt, and how a
-- theft from a belt continues and ends.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")
local theft_scene = require("tests.squirrels.theft_scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local BELT_POSITION = theft_scene.BELT_POSITION
local TICK = theft_scene.TICK
local assert_went_home_without_theft = theft_scene.assert_went_home_without_theft
local create_belt_line = theft_scene.create_belt_line
local fell_trees = theft_scene.fell_trees
local place = theft_scene.place
local run_real_ticks = theft_scene.run_real_ticks
local spawn_forest = scene.spawn_forest
local start_theft = theft_scene.start_theft
local surface = scene.surface
local total_belt_item_count = theft_scene.total_belt_item_count
local track_entity = scene.track_entity

local function player()
  return game.players[1]
end

local function total_debug_belt_block_count(belts)
  local total = 0

  for _, belt in ipairs(belts) do
    if belt.valid then
      total = total + remote.call(
        constants.mod_name,
        "debug_get_belt_block_count",
        surface().index,
        belt.position.x,
        belt.position.y
      )
    end
  end

  return total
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

describe("squirrels.belt_theft of one squirrel at a belt", function()
  local squirrel_id
  local record

  before_each(function()
    theft_scene.set_up()
    squirrel_id, record = theft_scene.spawn_squirrel()
  end)

  after_each(theft_scene.tear_down)

  local function carry(count)
    record.carrying = {name = "iron-plate", count = count, quality = "normal"}
  end

  local function grab_from_belt()
    assert.is_table(squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK))
  end

  it("ends when the squirrel carries a full stack, and starts no new wait", function()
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

  it("takes nothing when the squirrel already carries a full stack", function()
    local belt = place_belt(4)
    carry(prototypes.item["iron-plate"].stack_size)

    grab_from_belt()

    assert.equal(4, belt_count(belt))
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
  end)

  it("ends with the loot when a stocked feeder now protects the belt", function()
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

  it("ends when the belt is gone", function()
    local belt = place_belt(1)
    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    belt.destroy()

    squirrels.on_tick(TICK)

    assert_went_home_without_theft(record)
  end)

  it("ends with the loot when the belt is gone", function()
    local belt = place_belt(1)
    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    carry(1)
    belt.destroy()

    squirrels.on_tick(TICK)

    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)

  it("ends when the item left the belt before the first grab", function()
    local belt = place_belt(0)

    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    squirrels.on_tick(TICK)

    assert_went_home_without_theft(record)
  end)
end)

describe("squirrels.belt_theft in the game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  it("renders both the carried item and stolen count after a belt grab", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 4, "iron-plate", 20)

    for index = 1, 8 do
      local tree = trees[index]
      if tree and tree.valid then
        regions.note_tree_loss(surface().index, tree.position, 1, game.tick)
        tree.destroy()
      end
    end

    local snapshot = remote.call(
      constants.mod_name,
      "debug_force_single_belt_grab",
      surface().index,
      squirrel_id,
      belts[1].position.x,
      belts[1].position.y
    )

    assert.is_table(snapshot)
    assert.is_table(snapshot.carrying)
    assert.is_true(snapshot.carrying.count > 0)
    assert.is_true(snapshot.render_sprite)
    assert.is_true(snapshot.render_count)
  end)

  describe("with items of another quality", function()
    -- The base game has this quality besides "normal", so the test needs no other mod.
    local QUALITY = "quality-unknown"

    local function spawn_beside_belt(item_name, count, quality)
      local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, {x = BELT_ORIGIN.x + 6, y = BELT_ORIGIN.y}, game.tick)
      local belt = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 1, item_name, 0)[1]
      for _ = 1, count do
        assert.is_true(belt.get_transport_line(1).insert_at_back({name = item_name, count = 1, quality = quality}))
      end
      return squirrel_id, belt
    end

    it("keeps the quality of an item that it takes from a belt", function()
      local squirrel_id, belt = spawn_beside_belt("iron-plate", 1, QUALITY)

      squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, belt.position, game.tick)

      assert.same({name = "iron-plate", count = 1, quality = QUALITY}, storage.squirrels[squirrel_id].carrying)
      assert.equal(0, total_belt_item_count({belt}, "iron-plate"))
    end)

    it("does not mix qualities, and goes home when the belt has only another quality", function()
      local squirrel_id, belt = spawn_beside_belt("iron-plate", 1, "normal")
      storage.squirrels[squirrel_id].carrying = {name = "iron-plate", count = 1, quality = QUALITY}

      local snapshot = squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, belt.position, game.tick)

      assert.same({name = "iron-plate", count = 1, quality = QUALITY}, storage.squirrels[squirrel_id].carrying)
      assert.equal(1, total_belt_item_count({belt}, "iron-plate"))
      assert.equal("retreat", snapshot.mode)
    end)
  end)

  it("diverts nearby belt theft into feeder visits once a stocked feeder pacifies that belt area", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 4, "iron-plate", 40)

    for index = 1, 8 do
      local tree = trees[index]
      if tree and tree.valid then
        regions.note_tree_loss(surface().index, tree.position, 1, game.tick)
        tree.destroy()
      end
    end

    local feeder = track_entity(surface().create_entity({
      name = constants.names.feeder,
      position = {x = BELT_ORIGIN.x + 9, y = BELT_ORIGIN.y + 1},
      force = game.forces.player
    }))
    local inventory = feeder.get_inventory(defines.inventory.chest)

    assert.equal(constants.stocked_feeder_threshold, inventory.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))

    local before_first_grab = total_belt_item_count(belts, "iron-plate")
    local initial = remote.call(
      constants.mod_name,
      "debug_force_single_belt_grab",
      surface().index,
      squirrel_id,
      belts[1].position.x,
      belts[1].position.y
    )
    local after_first_grab = total_belt_item_count(belts, "iron-plate")

    assert.is_table(initial)
    assert.equal("blocking", initial.mode)
    assert.equal("feed", initial.intent)
    assert.equal(before_first_grab, after_first_grab)
    assert.is_nil(initial.carrying)

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_belt_grab_interval + constants.squirrel_update_interval
    )

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local after_runtime_count = total_belt_item_count(belts, "iron-plate")

    assert.equal(after_first_grab, after_runtime_count)
    if after then
      assert.is_false(after.mode == "blocking" and after.intent == "steal")
    end
  end)

  -- Issue #5: squirrels stole from belts although a filled feeder was nearby. These two tests
  -- let one pressured squirrel pick its own targets near a stocked belt in real game ticks,
  -- with and without a filled feeder inside the protection radius of every belt tile. The case
  -- without a feeder proves that the scenario can see theft at all.
  local function start_natural_theft_scenario(with_feeder, on_finished)
    local trees = spawn_forest(18, BELT_ORIGIN)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 18, y = BELT_ORIGIN.y}, 8, "iron-plate", 16)
    local feeder
    local feeder_capacity

    if with_feeder then
      feeder = track_entity(surface().create_entity({
        name = constants.names.feeder,
        position = {x = BELT_ORIGIN.x + 21, y = BELT_ORIGIN.y + 2},
        force = game.forces.player
      }))
      local inventory = feeder.get_inventory(defines.inventory.chest)
      feeder_capacity = #inventory * prototypes.item[constants.names.nut].stack_size
      assert.equal(feeder_capacity, inventory.insert({name = constants.names.nut, count = feeder_capacity}))
    end

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())

    for index = 1, 8 do
      regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
      trees[index].destroy()
    end

    local initial = total_belt_item_count(belts, "iron-plate")

    assert.is_number(squirrel_id)
    assert.equal(16, initial)

    run_real_ticks(function()
      on_finished(initial, total_belt_item_count(belts, "iron-plate"), feeder, feeder_capacity)
    end)
  end

  it("lets a pressured squirrel steal from a belt that no feeder protects", function()
    start_natural_theft_scenario(false, function(initial, remaining)
      assert.is_true(remaining <= (initial - constants.squirrel_belt_grab_amount))
    end)
  end)

  it("keeps a pressured squirrel off a belt that a filled feeder protects", function()
    start_natural_theft_scenario(true, function(initial, remaining, feeder, feeder_capacity)
      assert.is_true(feeder.valid)

      local nuts = feeder.get_inventory(defines.inventory.chest).get_item_count(constants.names.nut)

      -- The squirrel was active near the belt: it ate from the feeder, which stayed stocked.
      assert.is_true(nuts < feeder_capacity)
      assert.is_true(nuts >= constants.stocked_feeder_threshold)
      assert.equal(initial, remaining)
    end)
  end)

  it("stays on belts long enough to steal a meaningful stack before retreating", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 8, "iron-plate", 16)
    fell_trees(trees, 8)
    local initial = total_belt_item_count(belts, "iron-plate")

    run_real_ticks(function()
      local missing = initial - total_belt_item_count(belts, "iron-plate")
      assert.is_true(missing >= constants.squirrel_belt_grab_amount)
      assert.equal(missing, theft_scene.stolen_total(BELT_ORIGIN, "iron-plate"))
    end)
  end)

  it("rides belts while inspecting and releases the blocked segment afterwards", function()
    spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 8, "iron-plate", 8)

    player().teleport({x = BELT_ORIGIN.x - 10, y = BELT_ORIGIN.y}, surface())

    local initial = remote.call(constants.mod_name, "debug_force_belt_sit", surface().index, squirrel_id, belts[1].position.x, belts[1].position.y)

    assert.is_table(initial)
    assert.equal(constants.names.squirrel_sitting, initial.entity_name)
    assert.equal("blocking", initial.mode)
    assert.equal("inspect", initial.intent)
    assert.is_true(initial.belt_riding)
    assert.is_true(initial.belt_pose_render)
    assert.equal(1, total_debug_belt_block_count(belts))

    local before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", 60 * 2)
    local during = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(before)
    assert.is_table(during)
    assert.equal(constants.names.squirrel_sitting, during.entity_name)
    assert.equal("blocking", during.mode)
    assert.equal("inspect", during.intent)
    assert.is_true(during.belt_riding)
    assert.is_true(during.belt_pose_render)
    assert.is_true(during.position.x > (before.position.x + 0.5))
    assert.equal(1, total_debug_belt_block_count(belts))

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_belt_inspect_duration + constants.squirrel_update_interval
    )

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(after)
    assert.equal(constants.names.squirrel, after.entity_name)
    assert.is_false(after.belt_riding)
    assert.is_false(after.belt_pose_render)
    assert.is_true(after.mode == "roam" or after.mode == "idle")
    assert.equal(0, total_debug_belt_block_count(belts))
  end)

  it("rate-limits belt theft per squirrel and per region", function()
    create_belt_line({x = BELT_ORIGIN.x + 12, y = BELT_ORIGIN.y - 4}, 6, "iron-plate", 40)
    create_belt_line({x = BELT_ORIGIN.x + 12, y = BELT_ORIGIN.y - 8}, 6, "copper-plate", 40)
    theft_scene.spawn_pressured_pair(BELT_ORIGIN)
    theft_scene.expect_rate_limited_thefts()
  end)
end)
