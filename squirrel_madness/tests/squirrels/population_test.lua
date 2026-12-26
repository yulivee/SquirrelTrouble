-- Behavioral tests for scripts/squirrels/population.lua. Installs the submodule
-- with controllable stubs for the hub callbacks and exercises the spawn-site
-- helpers, region counting and the removal of distant squirrels against live entities, trees and
-- storage. The tests at the end run the real ensure_population_in_region and
-- seed_chunk_population through the debug remote.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local storage_ops = require("scripts.squirrels.storage")
local population_module = require("scripts.squirrels.population")
local position_ops = require("scripts.squirrels.position")
local scene = require("tests.squirrels.scene")
local theft_scene = require("tests.squirrels.theft_scene")

local AREA = {x = 300, y = 300}
local TREE_NAME = "tree-01"

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function reset_population_storage()
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_stashes = {}
end

---@param area BoundingBox
local function clear_trees(area)
  for _, tree in ipairs(surface().find_entities_filtered({area = area, type = "tree"})) do
    tree.destroy()
  end
end

describe("squirrels.population submodule", function()
  local population ---@type table<string, function>
  local removed_ids ---@type table<integer, boolean>
  local spawned_trees ---@type LuaEntity[]
  local squirrel_entities ---@type LuaEntity[]

  ---@param overrides table<string, function>?
  ---@return SquirrelPopulation
  local function install_population(overrides)
    local deps = {
      create_record = function() end,
      process_idle_decision = function() end,
      ensure_squirrel_force = function() return game.forces.player end,
      region_report = function() return nil end,
      chunk_area = function() return nil end,
      ---@param reference LuaEntity
      ---@return LuaEntity
      resolve_entity_reference = function(reference) return reference end,
      ---@param squirrel_id integer
      remove_record = function(squirrel_id)
        removed_ids[squirrel_id] = true
        storage.squirrels[squirrel_id] = nil
      end,
      deposit_or_spill = function() end
    }
    for key, value in pairs(overrides or {}) do
      deps[key] = value
    end
    return population_module.install(deps)
  end

  before_each(function()
    reset_population_storage()
    removed_ids = {}
    spawned_trees = {}
    squirrel_entities = {}
    surface().request_to_generate_chunks(AREA, 1)
    surface().force_generate_chunk_requests()
    population = install_population()
  end)

  after_each(function()
    for _, tree in ipairs(spawned_trees) do
      if tree and tree.valid then
        tree.destroy()
      end
    end
    for _, entity in ipairs(squirrel_entities) do
      if entity and entity.valid then
        entity.destroy()
      end
    end
    reset_population_storage()
  end)

  it("finds a spawnable position near a clear anchor", function()
    local position = population.spawn_position_near_anchor(surface(), AREA, 8, game.forces.player, nil)

    assert.is_not_nil(position)
    assert.is_number(position.x)
    assert.is_number(position.y)
  end)

  it("places a spawn near forest trees in a region", function()
    for index = 1, 6 do
      local tree = surface().create_entity({
        name = TREE_NAME,
        position = {x = AREA.x + (index * 2), y = AREA.y}
      })
      spawned_trees[#spawned_trees + 1] = tree
    end

    local coord = regions.position_to_region_coord(AREA)
    local position = population.eligible_spawn_position(surface(), coord.x, coord.y, 0, game.forces.player)

    assert.is_not_nil(position)
  end)

  ---@param name string
  ---@param position MapPosition
  local function place_tree(name, position)
    local tree = surface().create_entity({name = name, position = position})
    assert.is_not_nil(tree)
    spawned_trees[#spawned_trees + 1] = tree
  end

  it("places every spawn near the living tree and none near saplings or dead trunks", function()
    local coord = regions.position_to_region_coord(AREA)
    local area = regions.region_area(coord.x, coord.y)
    local living = {x = area.left_top.x + 8, y = area.left_top.y + 8}
    clear_trees(area)
    place_tree(TREE_NAME, living)
    place_tree(constants.names.nut_sapling, {x = area.right_bottom.x - 8, y = area.right_bottom.y - 8})
    for column, name in ipairs(constants.dead_tree_entity_names) do
      place_tree(name, {x = area.right_bottom.x - 8 - (column * 4), y = area.right_bottom.y - 8})
    end

    for existing_count = 0, 3 do
      local position = population.eligible_spawn_position(surface(), coord.x, coord.y, existing_count, game.forces.player)
      assert.is_not_nil(position)
      local dx, dy = position.x - living.x, position.y - living.y
      assert.is_true((dx * dx) + (dy * dy) <= 15 * 15)
    end
  end)

  it("seeds no squirrel in a new chunk that has only saplings and dead trunks", function()
    local chunk = {x = math.floor(AREA.x / constants.chunk_size), y = math.floor(AREA.y / constants.chunk_size)}
    local area = {
      left_top = {x = chunk.x * constants.chunk_size, y = chunk.y * constants.chunk_size},
      right_bottom = {x = (chunk.x + 1) * constants.chunk_size, y = (chunk.y + 1) * constants.chunk_size}
    }
    clear_trees(area)
    for column = 1, constants.squirrel_chunk_seed_min_tree_count do
      place_tree("dry-tree", {x = area.left_top.x + (column * 4), y = area.left_top.y + 8})
      place_tree(constants.names.nut_sapling, {x = area.left_top.x + (column * 4), y = area.left_top.y + 16})
    end

    population.seed_chunk_population(surface(), chunk, area, game.tick)
    local seeded = surface().find_entities_filtered({area = area, name = constants.names.squirrel})
    for _, squirrel in ipairs(seeded) do
      squirrel_entities[#squirrel_entities + 1] = squirrel
    end
    assert.equal(0, #seeded)
  end)

  it("counts squirrels recorded in a region index entry", function()
    local entry = storage_ops.get_region_squirrel_entry(surface().index, 9, 9)
    entry.count = 3

    assert.equal(3, population.count_region_squirrels(surface().index, 9, 9))
  end)

  it("removes squirrels in regions that are not active", function()
    local entity = surface().create_entity({
      name = "wooden-chest",
      position = {x = AREA.x + 5, y = AREA.y + 5},
      force = "neutral"
    })
    squirrel_entities[#squirrel_entities + 1] = entity
    storage.squirrels[1] = {entity = entity, surface_index = surface().index, carrying = nil}

    local entry = storage_ops.get_region_squirrel_entry(surface().index, 9, 9)
    entry.ids = {[1] = true}
    entry.count = 1

    population.remove_distant_squirrels({})

    assert.is_true(removed_ids[1])
    assert.is_false(entity.valid)
  end)

  it("keeps squirrels whose region is in the active set", function()
    local entity = surface().create_entity({
      name = "wooden-chest",
      position = {x = AREA.x + 6, y = AREA.y + 6},
      force = "neutral"
    })
    squirrel_entities[#squirrel_entities + 1] = entity
    storage.squirrels[1] = {entity = entity, surface_index = surface().index, carrying = nil}

    local entry = storage_ops.get_region_squirrel_entry(surface().index, 9, 9)
    entry.ids = {[1] = true}
    entry.count = 1

    local active_lookup = {[storage_ops.active_region_key(surface().index, 9, 9)] = true}
    population.remove_distant_squirrels(active_lookup)

    assert.is_nil(removed_ids[1])
    assert.is_true(entity.valid)
  end)

  it("treats the engineer and the map view as active places", function()
    local player = game.players[1]
    local engineer = player.character
    local engineer_position = player.physical_position
    player.set_controller({type = defines.controllers.remote, surface = surface(), position = AREA})
    local coords = population.active_region_coords()
    local near_engineer = position_ops.position_respects_player_buffer(surface().index, engineer_position, 10)
    local near_view = position_ops.position_respects_player_buffer(surface().index, AREA, 10)
    player.set_controller({type = defines.controllers.character, character = engineer})

    local active = {}
    for _, coord in ipairs(coords) do
      active[coord.region_x .. ":" .. coord.region_y] = true
    end
    local engineer_region = regions.position_to_region_coord(engineer_position)
    local view_region = regions.position_to_region_coord(AREA)
    assert.is_true(active[engineer_region.x .. ":" .. engineer_region.y])
    assert.is_true(active[view_region.x .. ":" .. view_region.y])
    assert.is_false(near_engineer)
    assert.is_false(near_view)
  end)
end)

describe("squirrels.population in the game", function()
  local BELT_ORIGIN = scene.BELT_ORIGIN
  local CHEST_ORIGIN = scene.CHEST_ORIGIN
  local fill_region_with_forest = scene.fill_region_with_forest
  local spawn_forest = scene.spawn_forest
  local track_entity = scene.track_entity

  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  local function player()
    return game.players[1]
  end

  -- The scene clears only the middle of the region, and natural trees count too.
  ---@param position MapPosition
  local function clear_region_trees(position)
    local coord = regions.position_to_region_coord(position)
    clear_trees(regions.region_area(coord.x, coord.y))
  end

  it("seeds initial squirrel presence during chunk generation for forested chunks", function()
    local chunk_x = math.floor(BELT_ORIGIN.x / constants.chunk_size)
    local chunk_y = math.floor(BELT_ORIGIN.y / constants.chunk_size)

    for x = 4, constants.chunk_size - 4, 5 do
      for y = 4, constants.chunk_size - 4, 5 do
        track_entity(surface().create_entity({
          name = TREE_NAME,
          position = {x = (chunk_x * constants.chunk_size) + x, y = (chunk_y * constants.chunk_size) + y}
        }))
      end
    end

    local created = remote.call(constants.mod_name, "debug_seed_squirrel_chunk", surface().index, chunk_x, chunk_y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(1, created)
    assert.equal(1, #report.squirrels)
  end)

  it("spawns visible squirrels only in eligible forest-edge regions", function()
    clear_region_trees(CHEST_ORIGIN)
    local barren = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)

    spawn_forest(18, BELT_ORIGIN)
    local created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(0, barren)
    assert.is_true(created >= 2)
    assert.equal(created, #report.squirrels)
  end)

  it("scales regional squirrel population with forest density", function()
    clear_region_trees(CHEST_ORIGIN)
    spawn_forest(12, CHEST_ORIGIN)

    local dense_coord = regions.position_to_region_coord(BELT_ORIGIN)
    fill_region_with_forest(dense_coord.x, dense_coord.y, 5)

    local sparse_created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)
    local dense_created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)

    assert.is_true(sparse_created >= 2)
    assert.is_true(dense_created > sparse_created)
  end)

  it("prefers spawning squirrels outside the player's immediate view when the forest has space", function()
    local coord = regions.position_to_region_coord(BELT_ORIGIN)

    fill_region_with_forest(coord.x, coord.y, 6)
    player().teleport({
      x = BELT_ORIGIN.x + 8,
      y = BELT_ORIGIN.y + 8
    }, surface())

    local created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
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

  it("replenishes regional squirrel population after a squirrel is removed", function()
    spawn_forest(24, BELT_ORIGIN)
    player().teleport(BELT_ORIGIN, surface())
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_true(#before.squirrels >= 2)
    assert.is_true(remote.call(constants.mod_name, "debug_kill_squirrel", before.squirrels[1].squirrel_id))

    local after_loss = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local replenished = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local final = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(#before.squirrels - 1, #after_loss.squirrels)
    assert.equal(1, replenished)
    assert.equal(#before.squirrels, #final.squirrels)
  end)
end)
