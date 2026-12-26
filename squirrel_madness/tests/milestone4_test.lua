-- Tests that cross several parts: a theft from the belt to the stash, and a player who selects or steps on
-- a squirrel. Tests of a single part sit next to it, for example in tests/squirrels/.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local theft_scene = require("tests.squirrels.theft_scene")

local FOREST_ORIGIN = {x = 1296, y = 144}
local BELT_ORIGIN = {x = 1360, y = 144}
local TREE_NAME = "tree-01"
local create_belt_line = theft_scene.create_belt_line
local fell_trees = theft_scene.fell_trees
local run_real_ticks = theft_scene.run_real_ticks
local square_area = theft_scene.square_area
local total_belt_item_count = theft_scene.total_belt_item_count
local spawned_entities ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

---@param entity LuaEntity?
---@return LuaEntity?
local function track_entity(entity)
  if entity then
    spawned_entities[#spawned_entities + 1] = entity
  end

  return entity
end

---@param count integer
---@param origin MapPosition
---@return LuaEntity[]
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

---@param entity LuaEntity
---@param region_x integer
---@param region_y integer
---@return integer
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

---@param region_x integer
---@param region_y integer
---@param spacing number
---@return LuaEntity[]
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

---@param origin MapPosition.struct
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
  prepare_origin(FOREST_ORIGIN)
  prepare_origin(BELT_ORIGIN)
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

    ---@cast first_stash -?
    ---@cast second_stash -?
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
end)
