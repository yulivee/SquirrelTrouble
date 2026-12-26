local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")
local theft_scene = require("tests.squirrels.theft_scene")

local BARREN_ORIGIN = {x = 1232, y = 80}
local FOREST_ORIGIN = {x = 1296, y = 144}
local BELT_ORIGIN = {x = 1360, y = 144}
local CHEST_ORIGIN = {x = 1424, y = 144}
local TREE_NAME = "tree-01"
local create_belt_line = theft_scene.create_belt_line
local fell_trees = theft_scene.fell_trees
local run_real_ticks = theft_scene.run_real_ticks
local square_area = theft_scene.square_area
local total_belt_item_count = theft_scene.total_belt_item_count
local spawned_entities

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

local function track_entity(entity)
  if entity then
    spawned_entities[#spawned_entities + 1] = entity
  end

  return entity
end

local function spawn_forest(count, origin)
  local trees = {}

  for index = 1, count do
    local x = origin.x + (((index - 1) % 6) * 4)
    local y = origin.y + (math.floor((index - 1) / 6) * 4)
    trees[#trees + 1] = track_entity(surface().create_entity({
      name = TREE_NAME,
      position = {x = x, y = y}
    }))
  end

  return trees
end

local function register_test_stash(entity, region_x, region_y)
  local surface_index = entity.surface.index
  local stash_id = storage.next_squirrel_stash_id
  local key = region_x .. "," .. region_y

  storage.next_squirrel_stash_id = stash_id + 1
  storage.squirrel_stashes[surface_index] = storage.squirrel_stashes[surface_index] or {}
  storage.squirrel_stashes[surface_index][stash_id] = {
    entity = entity,
    region_x = region_x,
    region_y = region_y
  }
  storage.squirrel_stashes_by_region[surface_index] = storage.squirrel_stashes_by_region[surface_index] or {}
  storage.squirrel_stashes_by_region[surface_index][key] = storage.squirrel_stashes_by_region[surface_index][key] or {
    ids = {}
  }
  storage.squirrel_stashes_by_region[surface_index][key].ids[stash_id] = true

  return stash_id
end

local function fill_region_with_forest(region_x, region_y, spacing)
  local area = regions.region_area(region_x, region_y)
  local trees = {}
  local step = spacing or 5

  for x = area.left_top.x + 4, area.right_bottom.x - 4, step do
    for y = area.left_top.y + 4, area.right_bottom.y - 4, step do
      trees[#trees + 1] = track_entity(surface().create_entity({
        name = TREE_NAME,
        position = {x = x, y = y}
      }))
    end
  end

  return trees
end

local function fill_chunk_with_forest(chunk_x, chunk_y, spacing)
  local area = {
    left_top = {x = chunk_x * constants.chunk_size, y = chunk_y * constants.chunk_size},
    right_bottom = {
      x = (chunk_x * constants.chunk_size) + constants.chunk_size,
      y = (chunk_y * constants.chunk_size) + constants.chunk_size
    }
  }
  local trees = {}
  local step = spacing or 5

  for x = area.left_top.x + 4, area.right_bottom.x - 4, step do
    for y = area.left_top.y + 4, area.right_bottom.y - 4, step do
      trees[#trees + 1] = track_entity(surface().create_entity({
        name = TREE_NAME,
        position = {x = x, y = y}
      }))
    end
  end

  return trees
end

local function prepare_origin(origin)
  surface().request_to_generate_chunks(origin, 2)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for x = origin.x - 24, origin.x + 24 do
    for y = origin.y - 24, origin.y + 24 do
      tiles[#tiles + 1] = {
        name = "grass-1",
        position = {x = x, y = y}
      }
    end
  end
  surface().set_tiles(tiles, true)

  for _, entity in ipairs(surface().find_entities_filtered({area = square_area(origin, 24)})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

local function reset_runtime_storage()
  storage.regions = {}
  storage.last_refresh_tick = 0
  storage.region_refresh_queue = {}
  storage.region_refresh_enqueued = {}
  storage.player_region_centers = {}
  storage.seeded_chunks = {}
  storage.saplings = {}
  storage.next_sapling_id = 1
  storage.harvested_nut_trees = {}
  storage.next_harvested_nut_tree_id = 1
  storage.pending_entity_replacements = {}
  storage.force_tutorials = {}
  storage.feeders = {}
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_stashes = {}
  storage.next_squirrel_stash_id = 1
  storage.squirrel_region_activity = {}
  storage.squirrel_target_cooldowns = {}
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_stashes_by_region = {}
  storage.squirrel_stash_target_counts = {}
  storage.squirrel_last_cleanup_tick = 0
  storage.squirrel_selection_overlays = {}
end

local function cleanup_area()
  return {
    left_top = {x = 1180, y = 32},
    right_bottom = {x = 1480, y = 256}
  }
end

before_each(function()
  spawned_entities = {}
  surface().clear_pollution()
  reset_runtime_storage()
  prepare_origin(BARREN_ORIGIN)
  prepare_origin(FOREST_ORIGIN)
  prepare_origin(BELT_ORIGIN)
  prepare_origin(CHEST_ORIGIN)
  player().teleport({x = 0, y = 0}, surface())
  local inventory = player().get_main_inventory()
  if inventory then
    inventory.clear()
  end
end)

after_each(function()
  surface().clear_pollution()
  reset_runtime_storage()

  for _, entity in ipairs(spawned_entities or {}) do
    if entity and entity.valid then
      entity.destroy()
    end
  end

  for _, entity in ipairs(surface().find_entities_filtered({
    area = cleanup_area(),
    name = {constants.names.squirrel, constants.names.stash, "transport-belt", "wooden-chest"}
  })) do
    if entity.valid then
      entity.destroy()
    end
  end
end)

describe("milestone 4 squirrel nuisance runtime", function()
  it("seeds initial squirrel presence during chunk generation for forested chunks", function()
    local chunk_x = math.floor(FOREST_ORIGIN.x / constants.chunk_size)
    local chunk_y = math.floor(FOREST_ORIGIN.y / constants.chunk_size)

    fill_chunk_with_forest(chunk_x, chunk_y, 5)

    local created = remote.call(constants.mod_name, "debug_seed_squirrel_chunk", surface().index, chunk_x, chunk_y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(1, created)
    assert.equal(1, #report.squirrels)
  end)

  it("spawns visible squirrels only in eligible forest-edge regions", function()
    local barren = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BARREN_ORIGIN.x, BARREN_ORIGIN.y)

    spawn_forest(18, FOREST_ORIGIN)
    local created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(0, barren)
    assert.is_true(created >= 2)
    assert.equal(created, #report.squirrels)
  end)

  it("scales regional squirrel population with forest density", function()
    spawn_forest(12, BARREN_ORIGIN)

    local dense_coord = regions.position_to_region_coord(FOREST_ORIGIN)
    fill_region_with_forest(dense_coord.x, dense_coord.y, 5)

    local sparse_created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BARREN_ORIGIN.x, BARREN_ORIGIN.y)
    local dense_created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)

    assert.is_true(sparse_created >= 2)
    assert.is_true(dense_created > sparse_created)
  end)

  it("refills active squirrel populations gradually instead of spawning a full region burst", function()
    spawn_forest(18, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())
    remote.call(constants.mod_name, "force_recompute_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)

    squirrels.on_tick(constants.squirrel_update_interval)
    local first = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    squirrels.on_tick(constants.squirrel_update_interval * 2)
    local second = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(1, #first.squirrels)
    assert.is_true(#second.squirrels >= 2)
  end)

  it("prefers spawning squirrels outside the player's immediate view when the forest has space", function()
    local coord = regions.position_to_region_coord(FOREST_ORIGIN)

    fill_region_with_forest(coord.x, coord.y, 6)
    player().teleport({
      x = FOREST_ORIGIN.x + 8,
      y = FOREST_ORIGIN.y + 8
    }, surface())

    local created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_true(created >= 1)
    assert.is_true(#report.squirrels >= 1)

    for _, squirrel in ipairs(report.squirrels) do
      local dx = squirrel.position.x - player().position.x
      local dy = squirrel.position.y - player().position.y
      local distance_squared = (dx * dx) + (dy * dy)

      assert.is_true(distance_squared >= (constants.squirrel_spawn_relaxed_player_buffer ^ 2))
    end
  end)

  it("keeps spawned squirrels present across multiple runtime updates", function()
    spawn_forest(24, FOREST_ORIGIN)
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    player().teleport(FOREST_ORIGIN, surface())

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

  it("tracks calm, curious, mischievous, agitated, and grieving state selection", function()
    local trees = spawn_forest(18, FOREST_ORIGIN)

    assert.equal("calm", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y))

    regions.note_tree_loss(surface().index, trees[1].position, 1, game.tick)
    trees[1].destroy()
    assert.equal("curious", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y))

    for index = 2, 4 do
      regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
      trees[index].destroy()
    end
    assert.equal("mischievous", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y))

    for index = 5, 8 do
      regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
      trees[index].destroy()
    end
    assert.equal("agitated", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y))

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x + 2, FOREST_ORIGIN.y + 2)

    assert.is_number(squirrel_id)
    assert.is_true(remote.call(constants.mod_name, "debug_kill_squirrel", squirrel_id))
    assert.equal("grieving", remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y))
  end)

  it("shows and clears the feeder protection-radius overlay for the selecting player", function()
    spawn_forest(18, BELT_ORIGIN)
    local feeder = track_entity(surface().create_entity({
      name = constants.names.feeder,
      position = {x = BELT_ORIGIN.x + 9, y = BELT_ORIGIN.y + 2},
      force = game.forces.player
    }))
    local inventory = feeder.get_inventory(defines.inventory.chest)

    assert.is_not_nil(inventory)
    assert.equal(constants.stocked_feeder_threshold, inventory.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))

    local shown = remote.call(
      constants.mod_name,
      "debug_show_feeder_overlay",
      player().index,
      surface().index,
      feeder.position.x,
      feeder.position.y
    )
    local overlay = remote.call(constants.mod_name, "debug_get_feeder_overlay_state", player().index)

    assert.is_table(shown)
    assert.is_true(shown.stocked)
    assert.is_table(overlay)
    assert.is_true(overlay.stocked)
    assert.equal(constants.squirrel_feeder_protection_radius, overlay.radius)
    assert.equal(2, overlay.render_count)

    assert.is_true(remote.call(constants.mod_name, "debug_clear_feeder_overlay", player().index))
    assert.is_nil(remote.call(constants.mod_name, "debug_get_feeder_overlay_state", player().index))
  end)

  it("shows and clears squirrel local and belt-interest overlays for the selecting player", function()
    spawn_forest(18, FOREST_ORIGIN)

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x + 4, FOREST_ORIGIN.y + 4)
    local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local original = constants.debug_squirrel_selection_overlay

    assert.is_number(squirrel_id)
    assert.is_table(snapshot)

    constants.debug_squirrel_selection_overlay = true

    local shown = remote.call(
      constants.mod_name,
      "debug_show_squirrel_overlay",
      player().index,
      surface().index,
      snapshot.position.x,
      snapshot.position.y
    )
    local overlay = remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index)

    assert.is_table(shown)
    assert.is_table(overlay)
    assert.equal(shown.local_radius, overlay.local_radius)
    assert.equal(shown.belt_interest_radius, overlay.belt_interest_radius)
    assert.is_true(overlay.belt_interest_radius > overlay.local_radius)
    assert.equal(shown.state, overlay.state)
    assert.equal(2, overlay.render_count)

    assert.is_true(remote.call(constants.mod_name, "debug_clear_squirrel_overlay", player().index))
    assert.is_nil(remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index))

    constants.debug_squirrel_selection_overlay = original
  end)

  it("keeps a clicked squirrel selected when the cursor moves across nearby entities", function()
    spawn_forest(18, FOREST_ORIGIN)
    local belts = create_belt_line({x = FOREST_ORIGIN.x + 10, y = FOREST_ORIGIN.y + 6}, 4, "iron-plate", 0)

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x + 6, FOREST_ORIGIN.y + 6)
    local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local squirrel = surface().find_entities_filtered({
      position = snapshot.position,
      name = constants.names.squirrel,
      limit = 1
    })[1]

    assert.is_table(snapshot)
    assert.is_not_nil(squirrel)

    player().update_selected_entity(squirrel.position)
    assert.is_not_nil(remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick))

    player().selected = nil

    local sat = remote.call(
      constants.mod_name,
      "debug_force_belt_sit",
      surface().index,
      squirrel_id,
      belts[1].position.x,
      belts[1].position.y
    )

    local restored = remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick + 1)

    assert.is_table(sat)
    assert.equal(constants.names.squirrel_sitting, sat.entity_name)
    assert.is_table(restored)
    assert.equal(constants.names.squirrel_sitting, restored.name)
    if player().selected then
      assert.equal(constants.names.squirrel_sitting, player().selected.name)
    else
      assert.is_true(restored.via_lock)
    end

    local chest = surface().create_entity({
      name = "wooden-chest",
      position = {x = FOREST_ORIGIN.x + 14, y = FOREST_ORIGIN.y + 8},
      force = game.forces.player
    })

    assert.is_not_nil(chest)

    player().update_selected_entity(chest.position)
    local hovered = remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick + 2)

    assert.is_table(hovered)
    assert.equal(constants.names.squirrel_sitting, hovered.name)

    player().update_selected_entity(chest.position)
    local reaffirmed = remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick + 3)

    assert.is_table(reaffirmed)
    assert.equal(constants.names.squirrel_sitting, reaffirmed.name)
  end)

  it("suppresses squirrel selection overlays when the debug flag is disabled", function()
    spawn_forest(18, FOREST_ORIGIN)

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x + 4, FOREST_ORIGIN.y + 4)
    local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local original = constants.debug_squirrel_selection_overlay

    assert.is_number(squirrel_id)
    assert.is_table(snapshot)

    constants.debug_squirrel_selection_overlay = false

    local shown = remote.call(
      constants.mod_name,
      "debug_show_squirrel_overlay",
      player().index,
      surface().index,
      snapshot.position.x,
      snapshot.position.y
    )
    local overlay = remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index)

    constants.debug_squirrel_selection_overlay = original

    assert.is_nil(shown)
    assert.is_nil(overlay)
  end)

  it("lets pressured squirrels range outward and raid nearby belts in an active forest-edge region", function()
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local trees = fill_region_with_forest(coord.x, coord.y, 8)
    -- Squirrels settle at the trees farthest from the player, in the south-east
    -- corner of the region. The belts are about 20 tiles west of them.
    local belts = create_belt_line({x = BELT_ORIGIN.x + 16, y = BELT_ORIGIN.y + 32}, 8, "iron-plate", 60)
    player().teleport({x = BELT_ORIGIN.x - 18, y = BELT_ORIGIN.y}, surface())

    local function squirrels_would_steal()
      local state = remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
      return state == "mischievous" or state == "agitated"
    end
    local felled = 0
    while felled < #trees and not squirrels_would_steal() do
      felled = felled + 1
      regions.note_tree_loss(surface().index, trees[felled].position, 1, game.tick)
      trees[felled].destroy()
    end
    assert.is_true(squirrels_would_steal())

    assert.is_true(
      remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y) >= 2
    )

    local initial = total_belt_item_count(belts, "iron-plate")
    run_real_ticks(function()
      assert.is_true(total_belt_item_count(belts, "iron-plate") <= (initial - constants.squirrel_belt_grab_amount))
    end)
  end)

  it("creates a visible forest stash and deposits stolen loot into it", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    create_belt_line({x = BELT_ORIGIN.x + 10, y = BELT_ORIGIN.y}, 8, "copper-plate", 16)
    fell_trees(trees, 8)

    run_real_ticks(function()
      local stashes = surface().find_entities_filtered({area = square_area(BELT_ORIGIN, 64), name = constants.names.stash})
      assert.equal(1, #stashes)
      local inventory = stashes[1].get_inventory(defines.inventory.chest)
      assert.is_true(inventory.get_item_count("copper-plate") >= constants.squirrel_belt_grab_amount)

      -- An empty stash goes away as soon as no squirrel uses it.
      remote.call(constants.mod_name, "debug_clear_surface_squirrels", surface().index)
      inventory.clear()
      assert.equal(1, remote.call(constants.mod_name, "debug_cleanup_empty_stashes", surface().index))
      assert.is_false(stashes[1].valid)
    end)
  end)

  it("creates an overflow stash instead of dropping carried loot when existing stashes are full", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local first_stash = track_entity(surface().create_entity({
      name = constants.names.stash,
      position = {x = BELT_ORIGIN.x + 3, y = BELT_ORIGIN.y + 4},
      force = "neutral"
    }))
    local second_stash = track_entity(surface().create_entity({
      name = constants.names.stash,
      position = {x = BELT_ORIGIN.x + 6, y = BELT_ORIGIN.y + 4},
      force = "neutral"
    }))
    create_belt_line({x = BELT_ORIGIN.x + 10, y = BELT_ORIGIN.y}, 8, "coal", 50)

    register_test_stash(first_stash, coord.x, coord.y)
    register_test_stash(second_stash, coord.x, coord.y)

    for _, stash in ipairs({first_stash, second_stash}) do
      local inventory = stash.get_inventory(defines.inventory.chest)
      assert.is_not_nil(inventory)
      assert.equal(50, inventory.insert({name = "stone", count = 50}))
      assert.equal(50, inventory.insert({name = "wood", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-ore", count = 50}))
      assert.equal(50, inventory.insert({name = "copper-ore", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-plate", count = 50}))
      assert.equal(50, inventory.insert({name = "copper-plate", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-gear-wheel", count = 50}))
      assert.equal(50, inventory.insert({name = "electronic-circuit", count = 50}))
      assert.is_false(inventory.can_insert({name = "coal", count = 1}))
    end

    fell_trees(trees, 8)

    run_real_ticks(function()
      local overflow_coal = 0
      for _, stash in ipairs(surface().find_entities_filtered({area = square_area(BELT_ORIGIN, 64), name = constants.names.stash})) do
        if stash.unit_number ~= first_stash.unit_number and stash.unit_number ~= second_stash.unit_number then
          overflow_coal = overflow_coal + stash.get_inventory(defines.inventory.chest).get_item_count("coal")
        end
      end
      assert.is_true(overflow_coal >= constants.squirrel_belt_grab_amount)
      assert.equal(0, surface().count_entities_filtered({area = square_area(BELT_ORIGIN, 64), name = "item-on-ground"}))
    end)
  end)

  it("exposes remote/debug inspection for squirrel state and local nuisance actions", function()
    spawn_forest(18, FOREST_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_number(squirrel_id)
    assert.equal(1, #report.squirrels)
    assert.equal(squirrel_id, report.squirrels[1].squirrel_id)
    assert.is_string(report.squirrels[1].state)
    assert.is_string(report.squirrels[1].mode)
    assert.is_table(report.squirrels[1].position)
  end)

  it("treats walking onto a squirrel as rough handling and makes it flee", function()
    spawn_forest(18, FOREST_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x + 6, FOREST_ORIGIN.y + 2)
    local before = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, FOREST_ORIGIN.x + 6, FOREST_ORIGIN.y + 2)
    local snapshot_before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_number(squirrel_id)
    assert.is_table(snapshot_before)

    local incident_id = remote.call(
      constants.mod_name,
      "debug_handle_player_step",
      player().index,
      snapshot_before.position.x,
      snapshot_before.position.y
    )
    local snapshot_after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local incidents = remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index)
    local incident = incidents[#incidents]
    local after = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, FOREST_ORIGIN.x + 6, FOREST_ORIGIN.y + 2)

    assert.is_number(incident_id)
    assert.is_table(snapshot_after)
    assert.is_table(incident)
    assert.equal(incident_id, incident.incident_id)
    assert.equal("rough-handling", incident.kind)
    assert.equal(player().index, incident.player_index)
    assert.equal(surface().index, incident.surface_index)
    assert.equal("flee", snapshot_after.mode)
    assert.equal(player().index, snapshot_after.feared_player_index)
    assert.is_not_nil(snapshot_after.destination)
    assert.is_true(snapshot_after.destination.x > snapshot_before.position.x)
    assert.is_true(after.rough_handling_penalty > before.rough_handling_penalty)
  end)

  it("can clear all squirrels on a surface in one debug call", function()
    spawn_forest(24, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local destroyed = remote.call(constants.mod_name, "debug_clear_surface_squirrels", surface().index)
    local after = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_true(#before.squirrels >= 2)
    assert.equal(#before.squirrels, destroyed)
    assert.equal(0, #after.squirrels)
  end)

  it("replenishes regional squirrel population after a squirrel is removed", function()
    spawn_forest(24, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_true(#before.squirrels >= 2)
    assert.is_true(remote.call(constants.mod_name, "debug_kill_squirrel", before.squirrels[1].squirrel_id))

    local after_loss = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local replenished = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    local final = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(#before.squirrels - 1, #after_loss.squirrels)
    assert.equal(1, replenished)
    assert.equal(#before.squirrels, #final.squirrels)
  end)

  it("culls squirrels outside the active player region set", function()
    spawn_forest(24, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)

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

  it("throttles the invalid-squirrel safety sweep instead of scanning every tick", function()
    spawn_forest(18, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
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

  it("spills carried loot when a squirrel vanishes without a removal event", function()
    spawn_forest(12, FOREST_ORIGIN)
    player().teleport(FOREST_ORIGIN, surface())

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, FOREST_ORIGIN.x, FOREST_ORIGIN.y)
    local record = storage.squirrels[squirrel_id]

    assert.is_not_nil(record)

    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local entity = surface().find_entities_filtered({
      position = report.squirrels[1].position,
      name = constants.names.squirrel,
      limit = 1
    })[1]

    assert.is_not_nil(entity)

    -- hard-won cargo: the case that hurts most if it disappears
    record.carrying = {name = "automation-science-pack", count = 4}

    local home = {x = record.home_position.x, y = record.home_position.y}

    for _, item in ipairs(surface().find_entities_filtered({
      name = "item-on-ground",
      position = home,
      radius = 12
    })) do
      item.destroy()
    end

    -- destroy() raises no event, so nothing has spilled the cargo yet
    local baseline_tick = game.tick
    entity.destroy()
    storage.squirrel_last_cleanup_tick = baseline_tick

    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", constants.squirrel_cleanup_interval)

    assert.is_nil(storage.squirrels[squirrel_id])

    local recovered = 0
    for _, item in ipairs(surface().find_entities_filtered({
      name = "item-on-ground",
      position = home,
      radius = 12
    })) do
      if item.stack and item.stack.valid_for_read and item.stack.name == "automation-science-pack" then
        recovered = recovered + item.stack.count
      end
      item.destroy()
    end

    assert.equal(4, recovered)
  end)

  it("keeps the relocation custom input registered for squirrel control", function()
    assert.is_not_nil(prototypes.custom_input[constants.names.relocation_input])
  end)
end)
