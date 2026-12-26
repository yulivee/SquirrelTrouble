-- Behavioral tests for scripts/squirrels/module.lua: the game loop over all squirrels and regions.
-- decisions_test.lua covers what a single squirrel does.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local stash = require("scripts.squirrels.stash")
local theft_scene = require("tests.squirrels.theft_scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local spawn_forest = scene.spawn_forest
local surface = scene.surface

local function player()
  return game.players[1]
end

describe("squirrels.module game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  it("updates a fleeing squirrel in every tick, and an idle one only at the update interval", function()
    local tick = theft_scene.TICK - 1
    local _, fleeing = theft_scene.spawn_squirrel()
    local _, idle = theft_scene.spawn_squirrel()
    fleeing.mode = "flee"
    fleeing.fear_until_tick = tick + 100
    fleeing.fear_position = BELT_ORIGIN
    fleeing.action_due_tick = tick
    idle.next_decision_tick = tick

    squirrels.on_tick(tick)

    assert.is_not_nil(fleeing.destination)
    assert.is_true(fleeing.action_due_tick > tick)
    assert.equal("idle", idle.mode)

    squirrels.on_tick(tick + 1)

    assert.are_not.equal("idle", idle.mode)
  end)

  it("refills active squirrel populations gradually instead of spawning a full region burst", function()
    spawn_forest(18, BELT_ORIGIN)
    player().teleport(BELT_ORIGIN, surface())
    remote.call(constants.mod_name, "force_recompute_at_position", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)

    squirrels.on_tick(constants.squirrel_update_interval)
    local first = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    squirrels.on_tick(constants.squirrel_update_interval * 2)
    local second = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(1, #first.squirrels)
    assert.is_true(#second.squirrels >= 2)
  end)

  it("keeps spawned squirrels present across multiple runtime updates", function()
    spawn_forest(24, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport(BELT_ORIGIN, surface())

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local before_ids = {}

    for _, squirrel in ipairs(before.squirrels) do
      before_ids[squirrel.squirrel_id] = true
    end

    local after = remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_move_timeout + constants.squirrel_decision_interval + 180
    )

    assert.is_true(#before.squirrels >= 2)
    assert.is_true(#after.squirrels >= #before.squirrels)

    for _, squirrel in ipairs(after.squirrels) do
      before_ids[squirrel.squirrel_id] = nil
    end

    assert.equal(0, table_size(before_ids))
  end)

  it("removes squirrels outside the active player region set", function()
    spawn_forest(24, BELT_ORIGIN)
    player().teleport(BELT_ORIGIN, surface())
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    player().teleport({x = 0, y = 0}, surface())

    local after = remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_update_interval
    )

    assert.is_true(#before.squirrels >= 2)
    assert.equal(0, #after.squirrels)
  end)

  it("removes an empty stash that no squirrel uses at the update interval", function()
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local empty = scene.track_entity(surface().create_entity({
      name = constants.names.stash,
      position = BELT_ORIGIN,
      force = "neutral"
    }))
    stash.register_stash(empty, coord.x, coord.y)

    squirrels.on_tick(theft_scene.TICK - 1)
    assert.is_true(empty.valid)

    squirrels.on_tick(theft_scene.TICK)
    assert.is_false(empty.valid)
  end)

  it("throttles the invalid-squirrel safety sweep instead of scanning every tick", function()
    spawn_forest(18, BELT_ORIGIN)
    player().teleport(BELT_ORIGIN, surface())

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local entity = surface().find_entities_filtered({
      position = report.squirrels[1].position,
      name = constants.names.squirrel,
      limit = 1
    })[1]

    assert.is_number(squirrel_id)
    assert.is_not_nil(entity)

    local baseline_tick = game.tick
    entity.destroy()
    storage.squirrel_last_cleanup_tick = baseline_tick

    assert.is_not_nil(storage.squirrels[squirrel_id])
    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", constants.squirrel_update_interval)
    assert.equal(baseline_tick, storage.squirrel_last_cleanup_tick)
    assert.is_not_nil(storage.squirrels[squirrel_id])

    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", constants.squirrel_cleanup_interval)

    assert.is_true(storage.squirrel_last_cleanup_tick > baseline_tick)
    assert.is_nil(storage.squirrels[squirrel_id])
  end)
end)

describe("squirrels.module relocation", function()
  local squirrel_id ---@type integer
  local record ---@type SquirrelRecord

  before_each(function()
    theft_scene.set_up()
    -- The game loop removes a squirrel that is more than one region away from every player.
    player().teleport({x = BELT_ORIGIN.x + 3, y = BELT_ORIGIN.y}, surface())
    squirrel_id = squirrels.debug_spawn_squirrel(surface().index, BELT_ORIGIN, game.tick) --[[@as integer]]
    record = storage.squirrels[squirrel_id]
    assert.is_not_nil(record)
  end)

  after_each(function()
    squirrels.debug_clear_surface(surface().index)
    theft_scene.tear_down()
  end)

  local function scare_and_relocate()
    squirrels.on_hurt(record.entity, game.tick, player())
    assert.equal("flee", record.mode)
    -- Only a squirrel that rests during its flight has this value.
    record.flee_goal_min_distance_squared = 1

    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    assert.is_table(squirrels.relocate_squirrel(squirrel_id, coord.x + 1, coord.y, game.tick))
  end

  it("lets a scared squirrel forget its fear and its flight", function()
    scare_and_relocate()

    assert.is_nil(record.feared_player_index)
    assert.is_nil(record.fear_until_tick)
    assert.is_nil(record.fear_position)
    assert.is_nil(record.flee_goal_position)
    assert.is_nil(record.flee_nearest_goal_distance)
    assert.is_nil(record.flee_nearest_goal_tick)
    assert.is_nil(record.flee_goal_min_distance_squared)
  end)

  it("lets a scared squirrel stay calm at its first decision in the new home", function()
    scare_and_relocate()

    -- Shorter than the fear.
    squirrels.debug_advance_runtime(constants.squirrel_decision_interval + constants.squirrel_update_interval)

    assert.equal(record, storage.squirrels[squirrel_id])
    assert.are_not.equal("idle", record.mode)
    assert.are_not.equal("flee", record.mode)
  end)

  -- Farther away than the regions around the player in which other squirrels live.
  local DISTANT_REGIONS = 3

  ---@return integer region_x
  ---@return integer region_y
  local function relocate_far_away()
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local region_x = coord.x + DISTANT_REGIONS
    surface().request_to_generate_chunks(regions.region_area(region_x, coord.y).left_top, 3)
    surface().force_generate_chunk_requests()
    assert.is_table(squirrels.relocate_squirrel(squirrel_id, region_x, coord.y, game.tick))
    return region_x, coord.y
  end

  it("keeps a relocated squirrel although no player is near, and still removes an ordinary one", function()
    relocate_far_away()
    local home = record.home_position
    local ordinary_id = squirrels.debug_spawn_squirrel(surface().index, {x = home.x + 4, y = home.y}, game.tick)
    assert.is_not_nil(storage.squirrels[ordinary_id])

    squirrels.debug_advance_runtime(constants.squirrel_update_interval)

    assert.equal(record, storage.squirrels[squirrel_id])
    assert.is_true(record.entity.valid)
    assert.is_nil(storage.squirrels[ordinary_id])
  end)

  it("counts a relocated squirrel in its new region when a player comes and goes", function()
    local region_x, region_y = relocate_far_away()
    local entry = storage.squirrel_region_index[surface().index][region_x .. "," .. region_y]
    assert.is_true(entry.ids[squirrel_id])
    local near = {x = record.home_position.x + 3, y = record.home_position.y}
    local far = {x = BELT_ORIGIN.x + 3, y = BELT_ORIGIN.y}

    for _, place in ipairs({near, far}) do
      player().teleport(place, surface())
      squirrels.debug_advance_runtime(constants.squirrel_update_interval)
      assert.equal(record, storage.squirrels[squirrel_id])
      assert.equal(entry, storage.squirrel_region_index[surface().index][region_x .. "," .. region_y])
      assert.equal(table_size(entry.ids), entry.count)
    end

    assert.same({[squirrel_id] = true}, entry.ids)
  end)
end)
