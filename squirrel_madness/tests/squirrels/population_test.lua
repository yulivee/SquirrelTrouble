-- Behavioral tests for scripts/squirrels/population.lua: the places where squirrels appear, how many
-- live in a region, their relocation, and the removal of distant squirrels, with real entities, trees, and storage.
-- The tests "in the game" run ensure_population_in_region and seed_chunk_population through the debug remote.

local belt_theft = require("scripts.squirrels.belt_theft")
local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local storage_ops = require("scripts.squirrels.storage")
local population = require("scripts.squirrels.population")
local position_ops = require("scripts.squirrels.position")
local record_ops = require("scripts.squirrels.record")
local scene = require("tests.scene")
local squirrels = require("scripts.squirrels.module")
local theft_scene = require("tests.squirrels.theft_scene")

local AREA = {x = 300, y = 300}
local TREE_NAME = "tree-01"
local surface = scene.surface

describe("squirrels.population submodule", function()
  before_each(function()
    scene.set_up(AREA)
  end)

  after_each(scene.tear_down)

  it("finds a spawnable position near a clear anchor", function()
    local position = population.spawn_position_near_anchor(surface(), AREA, 8, game.forces.player, nil)

    assert.is_not_nil(position)
    assert.is_number(position.x)
    assert.is_number(position.y)
  end)

  it("places a spawn near forest trees in a region", function()
    for index = 1, 6 do
      surface().create_entity({
        name = TREE_NAME,
        position = {x = AREA.x + (index * 2), y = AREA.y}
      })
    end

    local coord = regions.position_to_region_coord(AREA)
    local position = population.eligible_spawn_position(surface(), coord.x, coord.y, 0, game.forces.player)

    assert.is_not_nil(position)
  end)

  ---@param name string
  ---@param position MapPosition
  local function place_tree(name, position)
    assert.is_not_nil(surface().create_entity({name = name, position = position}))
  end

  it("places every spawn near the living tree and none near saplings or dead trunks", function()
    local coord = regions.position_to_region_coord(AREA)
    local area = regions.region_area(coord.x, coord.y)
    local living = {x = area.left_top.x + 8, y = area.left_top.y + 8}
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
    for column = 1, constants.squirrel_chunk_seed_min_tree_count do
      place_tree("dry-tree", {x = area.left_top.x + (column * 4), y = area.left_top.y + 8})
      place_tree(constants.names.nut_sapling, {x = area.left_top.x + (column * 4), y = area.left_top.y + 16})
    end

    population.seed_chunk_population(surface(), chunk, area, game.tick)
    assert.equal(0, surface().count_entities_filtered({area = area, name = constants.names.squirrel}))
  end)

  it("counts squirrels recorded in a region index entry", function()
    local entry = storage_ops.get_region_squirrel_entry(surface().index, 9, 9)
    entry.count = 3

    assert.equal(3, population.count_region_squirrels(surface().index, 9, 9))
  end)

  ---@return SquirrelRecord
  ---@return LuaEntity
  local function create_squirrel_in_region_9()
    local entity = surface().create_entity({name = constants.names.squirrel, position = {x = AREA.x + 5, y = AREA.y + 5}, force = "neutral"})
    assert.is_not_nil(entity)
    ---@cast entity -?
    return record_ops.create_record(entity, entity.position, 9, 9, game.tick) --[[@as SquirrelRecord]], entity
  end

  it("removes squirrels in regions that are not active", function()
    local record, entity = create_squirrel_in_region_9()

    population.remove_distant_squirrels({})

    assert.is_nil(storage.squirrels[record.squirrel_id])
    assert.equal(0, population.count_region_squirrels(surface().index, 9, 9))
    assert.is_false(entity.valid)
  end)

  it("keeps squirrels whose region is in the active set", function()
    local record, entity = create_squirrel_in_region_9()

    population.remove_distant_squirrels({{surface_index = surface().index, region_x = 9, region_y = 9}})

    assert.equal(record, storage.squirrels[record.squirrel_id])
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
  local BELT_ORIGIN = theft_scene.BELT_ORIGIN
  local CHEST_ORIGIN = theft_scene.CHEST_ORIGIN
  local fill_region_with_forest = scene.fill_region_with_forest
  local spawn_forest = scene.spawn_forest
  local track_entity = scene.track_entity

  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  local function player()
    return game.players[1]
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
    local barren = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, CHEST_ORIGIN.x, CHEST_ORIGIN.y)

    spawn_forest(18, BELT_ORIGIN)
    local created = remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.equal(0, barren)
    assert.is_true(created >= 2)
    assert.equal(created, #report.squirrels)
  end)

  it("scales regional squirrel population with forest density", function()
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

describe("squirrels.population in one region", function()
  local REGION_X, REGION_Y = 4, 4
  -- The middle of the region. The grass of tests/scene.lua around it covers exactly the region.
  local CENTER = {
    x = (REGION_X + 0.5) * constants.region_tile_span,
    y = (REGION_Y + 0.5) * constants.region_tile_span
  }
  local MIN_TREES = constants.squirrel_min_tree_count
  local STABLE_TREES = constants.squirrel_stable_tree_count
  local DENSE_TREES = constants.squirrel_dense_tree_count
  local MIN_HEALTH = constants.squirrel_min_forest_health
  local LIMIT = constants.max_visible_squirrels_per_region
  local player_position ---@type MapPosition
  local flooded_tiles = {} ---@type Tile[] the ground before the flood

  before_each(function()
    scene.set_up(CENTER)
    player_position = game.players[1].position
  end)
  after_each(function()
    game.players[1].teleport(player_position, surface())
    surface().set_tiles(flooded_tiles, false)
    flooded_tiles = {}
    scene.tear_down()
  end)

  ---@param dx number
  ---@param dy number
  ---@return MapPosition.struct
  local function from_center(dx, dy)
    return {x = CENTER.x + dx, y = CENTER.y + dy}
  end

  ---@param position MapPosition
  local function move_player(position)
    assert.is_true(game.players[1].teleport(position, surface()))
  end

  ---@param left MapPosition
  ---@param right MapPosition
  ---@return number
  local function distance(left, right)
    return math.sqrt((left.x - right.x) ^ 2 + (left.y - right.y) ^ 2)
  end

  ---@param position MapPosition
  local function plant(position)
    assert.is_not_nil(scene.track_entity(surface().create_entity({name = TREE_NAME, position = position})))
  end

  ---@param name string
  ---@param middle MapPosition.struct
  ---@param half_size integer
  local function lay_tiles(name, middle, half_size)
    local tiles = {}
    for x = middle.x - half_size, middle.x + half_size - 1 do
      for y = middle.y - half_size, middle.y + half_size - 1 do
        tiles[#tiles + 1] = {name = name, position = {x = x, y = y}}
      end
    end
    surface().set_tiles(tiles, false)
  end

  -- Also floods the land around the region, because the search reaches a few tiles over its edge.
  local function flood_region()
    local half_size = (constants.region_tile_span / 2) + 16
    if #flooded_tiles == 0 then
      for _, tile in ipairs(surface().find_tiles_filtered({
        area = {from_center(-half_size, -half_size), from_center(half_size, half_size)}
      })) do
        flooded_tiles[#flooded_tiles + 1] = {name = tile.name, position = tile.position}
      end
    end
    lay_tiles("water", CENTER, half_size)
  end

  ---@param position MapPosition.struct
  local function raise_island(position)
    lay_tiles("grass-1", position, 1)
  end

  ---@param existing_count integer?
  ---@return MapPosition.struct
  local function spawn_position(existing_count)
    local position = population.eligible_spawn_position(surface(), REGION_X, REGION_Y, existing_count, game.forces.player)
    assert.is_not_nil(position)
    ---@cast position MapPosition.struct
    return position
  end

  ---@return SquirrelRecord[]
  local function records()
    local list = {}
    for _, record in pairs(storage.squirrels) do
      list[#list + 1] = record
    end
    table.sort(list, function(left, right)
      return left.squirrel_id < right.squirrel_id
    end)
    return list
  end

  describe("number of squirrels", function()
    -- Runs the updates of the region until no more squirrels appear, and removes the squirrels again.
    ---@param values Partial<Region>
    ---@return integer
    local function squirrels_after_updates(values)
      ---@type table<string, number>
      local all_values = {
        tree_count = MIN_TREES,
        forest_health = MIN_HEALTH,
        squirrel_trust = 0,
        habitat_pressure = 0,
        squirrel_unrest = 0
      }
      for name, value in pairs(values --[[@as table<string, number>]]) do
        all_values[name] = value
      end
      scene.set_region_values(REGION_X, REGION_Y, all_values --[[@as Partial<Region>]])
      for _ = 1, LIMIT + 2 do
        population.ensure_population_in_region(surface(), REGION_X, REGION_Y, game.tick)
      end
      local count = population.count_region_squirrels(surface().index, REGION_X, REGION_Y)
      population.remove_distant_squirrels({})
      return count
    end

    ---@param value_name string
    ---@param cases {[1]: number, [2]: integer}[] the value and the expected number of squirrels
    local function assert_counts(value_name, cases)
      for _, case in ipairs(cases) do
        local count = squirrels_after_updates({[value_name] = case[1]})
        assert(count == case[2], value_name .. " " .. case[1] .. " gives " .. count .. " squirrels, not " .. case[2])
      end
    end

    it("is zero with too few trees or too little forest health", function()
      assert.equal(1, squirrels_after_updates({}))
      assert.equal(0, squirrels_after_updates({tree_count = MIN_TREES - 1, forest_health = 100}))
      assert.equal(0, squirrels_after_updates({tree_count = DENSE_TREES, forest_health = MIN_HEALTH - 1}))
    end)

    it("grows with the number of trees", function()
      local step = constants.squirrel_tree_count_per_population_step
      -- The first step of the tree count ends at the dense forest, so two squirrels come at once there.
      assert.equal(DENSE_TREES, MIN_TREES + step)
      assert_counts("tree_count", {
        {STABLE_TREES - 1, 1},
        {STABLE_TREES, 2},
        {DENSE_TREES - 1, 2},
        {DENSE_TREES, 4},
        {DENSE_TREES + step - 1, 4},
        {DENSE_TREES + step, 5}
      })
    end)

    it("grows with forest health", function()
      assert_counts("forest_health", {{24, 1}, {25, 2}, {39, 2}, {40, 3}, {100, 3}})
    end)

    it("grows with the trust of the squirrels", function()
      assert_counts("squirrel_trust", {{34, 1}, {35, 2}, {49, 2}, {50, 3}, {100, 3}})
    end)

    it("grows with habitat pressure", function()
      assert_counts("habitat_pressure", {{39, 1}, {40, 2}, {59, 2}, {60, 3}, {100, 3}})
    end)

    it("grows with the unrest of the squirrels", function()
      assert_counts("squirrel_unrest", {{34, 1}, {35, 2}, {54, 2}, {55, 3}, {100, 3}})
    end)

    it("stops at the limit for a region", function()
      local step = constants.squirrel_tree_count_per_population_step
      -- With high pressure, the dense forest has six squirrels. Two more steps of trees reach the limit.
      local at_limit = DENSE_TREES + (2 * step)
      assert.equal(LIMIT - 1, squirrels_after_updates({tree_count = at_limit - 1, habitat_pressure = 100}))
      assert.equal(LIMIT, squirrels_after_updates({tree_count = at_limit, habitat_pressure = 100}))
      assert.equal(LIMIT, squirrels_after_updates({tree_count = at_limit + step, habitat_pressure = 100}))
    end)
  end)

  describe("place near an anchor", function()
    it("is on the side away from the player, whatever that side is", function()
      local buffer, radius = constants.squirrel_spawn_player_buffer, 8
      for step = 0, 7 do
        local angle = step * math.pi / 4
        local player = from_center(12 * math.cos(angle), 12 * math.sin(angle))
        move_player(player)
        local position = population.spawn_position_near_anchor(surface(), CENTER, radius, game.forces.player, buffer)
        assert(position, "no place with the player at direction " .. step)
        assert.is_true(distance(position, game.players[1].position) >= buffer)
        assert.is_true(distance(position, CENTER) <= radius + 0.01)
      end
    end)

    it("is searched up to the given radius and not closer to the player than allowed", function()
      move_player(CENTER)
      local buffer = constants.squirrel_spawn_relaxed_player_buffer
      local position = population.spawn_position_near_anchor(surface(), CENTER, buffer + 2, game.forces.player, buffer)
      assert.is_not_nil(position)
      ---@cast position -?
      assert.is_true(distance(position, CENTER) >= buffer)
      assert.is_nil(population.spawn_position_near_anchor(surface(), CENTER, buffer - 2, game.forces.player, buffer))
    end)
  end)

  describe("place in the region", function()
    it("is at the trees farthest from the player, and each squirrel gets another tree", function()
      local offsets = {-25, -15, -5, 5, 15, 25}
      for _, dx in ipairs(offsets) do
        plant(from_center(dx, 0))
      end

      ---@param position MapPosition.struct
      ---@return number
      local function nearest_offset(position)
        local nearest = offsets[1]
        for _, dx in ipairs(offsets) do
          if distance(position, from_center(dx, 0)) < distance(position, from_center(nearest, 0)) then
            nearest = dx
          end
        end
        return nearest
      end

      for _, side in ipairs({-1, 1}) do
        move_player(from_center(side * 50, 0))
        local used = {}
        for existing_count = 0, 4 do
          used[#used + 1] = nearest_offset(spawn_position(existing_count))
        end
        -- Only the four farthest trees count, so the fifth squirrel is at the first tree again.
        assert.same({side * -25, side * -15, side * -5, side * 5, side * -25}, used)
      end
    end)

    it("is close to the tree when only a place diagonal to it is free", function()
      for _, side in ipairs({{1, 1}, {-1, 1}, {1, -1}, {-1, -1}}) do
        flood_region()
        plant(CENTER)
        local near = from_center(side[1] * 12, side[2] * 12)
        raise_island(near)
        for _, corner in ipairs({{1, 1}, {-1, 1}, {1, -1}, {-1, -1}}) do
          raise_island(from_center(corner[1] * 24, corner[2] * 24))
        end
        assert.is_true(distance(spawn_position(), near) <= 2)
      end
    end)

    it("is found in every part of a region without trees", function()
      flood_region()
      for _, dx in ipairs({-30, 0, 30}) do
        for _, dy in ipairs({-30, 0, 30}) do
          local island = from_center(dx, dy)
          raise_island(island)
          assert.is_true(distance(spawn_position(), island) <= 2)
          lay_tiles("water", island, 1)
        end
      end
      assert.is_nil(population.eligible_spawn_position(surface(), REGION_X, REGION_Y, 0, game.forces.player))
    end)

    it("is in the quarter opposite to the player in a region without trees", function()
      for _, side in ipairs({{1, 1}, {-1, 1}, {1, -1}, {-1, -1}}) do
        move_player(from_center(side[1] * 24, side[2] * 24))
        local position = spawn_position()
        assert.is_true((position.x - CENTER.x) * side[1] < 0)
        assert.is_true((position.y - CENTER.y) * side[2] < 0)
      end
    end)
  end)

  it("fills the regions around the player in an update, and puts distant squirrels away", function()
    move_player(CENTER)
    plant(from_center(-10, 0))
    scene.set_region_values(REGION_X, REGION_Y, {tree_count = DENSE_TREES, forest_health = 100})
    local distant = record_ops.create_record(surface().create_entity({
      name = constants.names.squirrel, position = from_center(10, 10), force = "neutral"
    }), CENTER, REGION_X + constants.squirrel_active_region_radius + 1, REGION_Y, game.tick) --[[@as SquirrelRecord]]

    population.update(game.tick)

    assert.is_nil(storage.squirrels[distant.squirrel_id])
    assert.is_false(distant.entity.valid)
    assert.equal(1, population.count_region_squirrels(surface().index, REGION_X, REGION_Y))
  end)

  it("adds one squirrel in an update, and a full region uses different trees", function()
    for _, dx in ipairs({-25, -15, -5, 5, 15, 25}) do
      for _, dy in ipairs({-20, 0, 20}) do
        plant(from_center(dx, dy))
      end
    end
    scene.set_region_values(REGION_X, REGION_Y, {tree_count = DENSE_TREES, forest_health = 100})

    assert.equal(1, population.ensure_population_in_region(surface(), REGION_X, REGION_Y, game.tick))
    assert.is_true(population.ensure_population_in_region(surface(), REGION_X, REGION_Y, game.tick, true) >= 3)

    local found = records()
    for first = 1, 4 do
      for second = first + 1, 4 do
        assert.is_true(distance(found[first].home_position, found[second].home_position) > 5)
      end
    end
  end)

  it("treats exactly the regions around the player as active", function()
    move_player(CENTER)
    local radius = constants.squirrel_active_region_radius
    local seen = {}
    for _, coord in ipairs(population.active_region_coords()) do
      assert.equal(surface().index, coord.surface_index)
      assert.is_true(math.abs(coord.region_x - REGION_X) <= radius)
      assert.is_true(math.abs(coord.region_y - REGION_Y) <= radius)
      seen[coord.region_x .. ":" .. coord.region_y] = true
    end
    assert.equal(((2 * radius) + 1) ^ 2, table_size(seen))
  end)

  describe("new chunk", function()
    local CHUNK = {x = REGION_X * constants.region_chunk_span, y = (REGION_Y * constants.region_chunk_span) + 1}
    local MIN_SEED_TREES = constants.squirrel_chunk_seed_min_tree_count
    local other_surfaces = {} ---@type LuaSurface[]

    after_each(function()
      for _, other in ipairs(other_surfaces) do
        game.delete_surface(other)
      end
      other_surfaces = {}
    end)

    ---@param target LuaSurface
    ---@param chunk ChunkPosition
    ---@param count integer
    local function plant_in_chunk(target, chunk, count)
      for index = 1, count do
        assert.is_not_nil(target.create_entity({
          name = TREE_NAME,
          position = {x = (chunk.x * constants.chunk_size) + (index * 4), y = (chunk.y * constants.chunk_size) + 16}
        }))
      end
    end

    it("gets a squirrel of its region only with enough trees", function()
      plant_in_chunk(surface(), CHUNK, MIN_SEED_TREES - 1)
      assert.equal(0, population.seed_chunk_population(surface(), CHUNK))
      assert.equal(0, #records())

      plant({x = (CHUNK.x * constants.chunk_size) + 16, y = (CHUNK.y * constants.chunk_size) + 24})
      assert.equal(1, population.seed_chunk_population(surface(), CHUNK))
      assert.equal(1, population.count_region_squirrels(surface().index, REGION_X, REGION_Y))
      assert.equal(game.tick, records()[1].next_decision_tick)
    end)

    it("gets no squirrel when its region already has four", function()
      plant_in_chunk(surface(), CHUNK, MIN_SEED_TREES)
      for _ = 1, 4 do
        assert.equal(1, population.seed_chunk_population(surface(), CHUNK))
      end
      assert.equal(0, population.seed_chunk_population(surface(), CHUNK))

      local entry = storage_ops.get_region_squirrel_entry(surface().index, REGION_X, REGION_Y)
      assert.equal(4, entry.count)
      entry.count = 5
      assert.equal(0, population.seed_chunk_population(surface(), CHUNK))
    end)

    it("gets no squirrel when every place is under water", function()
      flood_region()
      plant_in_chunk(surface(), CHUNK, MIN_SEED_TREES)
      assert.equal(0, population.seed_chunk_population(surface(), CHUNK))
    end)

    it("gets no squirrel on another surface or without one", function()
      assert.equal(0, population.seed_chunk_population(nil, CHUNK))
      for _, name in ipairs({"a-forest", "z-forest"}) do
        local other = game.create_surface(name)
        other_surfaces[#other_surfaces + 1] = other
        other.request_to_generate_chunks({16, 16}, 1)
        other.force_generate_chunk_requests()
        local tiles = {}
        for x = 0, constants.chunk_size - 1 do
          for y = 0, constants.chunk_size - 1 do
            tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
          end
        end
        other.set_tiles(tiles)
        plant_in_chunk(other, {x = 0, y = 0}, MIN_SEED_TREES)
        assert.equal(0, population.seed_chunk_population(other, {x = 0, y = 0}))
      end
      assert.equal(0, #records())
    end)
  end)
end)

describe("squirrels.population relocation", function()
  local squirrel_id ---@type integer
  local record ---@type SquirrelRecord

  before_each(function()
    theft_scene.set_up()
    -- The game loop removes a squirrel that is more than one region away from every player.
    game.players[1].teleport({x = theft_scene.BELT_ORIGIN.x + 3, y = theft_scene.BELT_ORIGIN.y}, surface())
    squirrel_id = squirrels.debug_spawn_squirrel(surface().index, theft_scene.BELT_ORIGIN, game.tick) --[[@as integer]]
    record = storage.squirrels[squirrel_id]
    assert.is_not_nil(record)
  end)

  after_each(function()
    squirrels.debug_clear_surface(surface().index)
    theft_scene.tear_down()
  end)

  local function scare_and_relocate()
    squirrels.on_hurt(record.entity, game.tick, game.players[1])
    assert.equal("flee", record.mode)
    -- Only a squirrel that rests during its flight has this value.
    record.flight_goal_min_distance_squared = 1

    local coord = regions.position_to_region_coord(theft_scene.BELT_ORIGIN)
    assert.is_table(population.relocate(squirrel_id, coord.x + 1, coord.y, game.tick))
  end

  it("lets a scared squirrel forget its fear and its flight", function()
    scare_and_relocate()

    assert.is_nil(record.feared_player_index)
    assert.is_nil(record.fear_until_tick)
    assert.is_nil(record.fear_position)
    assert.is_nil(record.flight_goal_position)
    assert.is_nil(record.flight_nearest_goal_distance)
    assert.is_nil(record.flight_nearest_goal_tick)
    assert.is_nil(record.flight_goal_min_distance_squared)
  end)

  it("ends what the squirrel did before", function()
    local belt = theft_scene.place("transport-belt", {x = theft_scene.BELT_ORIGIN.x + 2, y = theft_scene.BELT_ORIGIN.y})
    belt_theft.start_belt_block(record, record.entity, belt, game.tick)
    record.feeder_nibbles_remaining = 2
    assert.equal(constants.names.squirrel_belt_crouching, record.entity.name)

    local coord = regions.position_to_region_coord(theft_scene.BELT_ORIGIN)
    assert.is_table(population.relocate(squirrel_id, coord.x + 1, coord.y, game.tick))

    assert.equal("idle", record.mode)
    assert.equal(constants.names.squirrel_sitting, record.entity.name)
    assert.equal(squirrel_id, squirrels.squirrel_id_for_entity(record.entity))
    assert.is_nil(record.target)
    assert.is_nil(record.belt_ride)
    assert.is_nil(record.blocking_until_tick)
    assert.is_nil(record.feeder_nibbles_remaining)
    assert.same({}, storage.squirrel_belt_block_counts)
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
    local coord = regions.position_to_region_coord(theft_scene.BELT_ORIGIN)
    local region_x = coord.x + DISTANT_REGIONS
    surface().request_to_generate_chunks(regions.region_area(region_x, coord.y).left_top, 3)
    surface().force_generate_chunk_requests()
    assert.is_table(population.relocate(squirrel_id, region_x, coord.y, game.tick))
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
    local far = {x = theft_scene.BELT_ORIGIN.x + 3, y = theft_scene.BELT_ORIGIN.y}

    for _, place in ipairs({near, far}) do
      game.players[1].teleport(place, surface())
      squirrels.debug_advance_runtime(constants.squirrel_update_interval)
      assert.equal(record, storage.squirrels[squirrel_id])
      assert.equal(entry, storage.squirrel_region_index[surface().index][region_x .. "," .. region_y])
      assert.equal(table_size(entry.ids), entry.count)
    end

    assert.same({[squirrel_id] = true}, entry.ids)
  end)

  it("lets a relocated squirrel make its first decision only after the usual interval", function()
    local coord = regions.position_to_region_coord(theft_scene.BELT_ORIGIN)
    local last_tick_of_rest = theft_scene.TICK + constants.squirrel_decision_interval - 1
    assert.is_table(population.relocate(squirrel_id, coord.x + 1, coord.y, theft_scene.TICK))

    squirrels.debug_advance_runtime(constants.squirrel_decision_interval - 1, theft_scene.TICK)
    assert.equal("idle", record.mode)

    squirrels.debug_advance_runtime(constants.squirrel_update_interval, last_tick_of_rest)
    assert.are_not.equal("idle", record.mode)
  end)

  describe("into a region under water", function()
    -- The search for a free place also looks a few tiles outside of the region.
    local SHORE = 16
    local dry_tiles ---@type Tile[]
    local region_x ---@type integer
    local region_y ---@type integer

    before_each(function()
      local coord = regions.position_to_region_coord(theft_scene.BELT_ORIGIN)
      region_x, region_y = coord.x, coord.y + DISTANT_REGIONS
      local area = regions.region_area(region_x, region_y)
      local flooded = {
        {area.left_top.x - SHORE, area.left_top.y - SHORE},
        {area.right_bottom.x + SHORE, area.right_bottom.y + SHORE}
      }
      surface().request_to_generate_chunks(area.left_top, 4)
      surface().force_generate_chunk_requests()

      dry_tiles = {}
      local water = {}
      for _, tile in ipairs(surface().find_tiles_filtered({area = flooded})) do
        dry_tiles[#dry_tiles + 1] = {name = tile.name, position = tile.position}
        water[#water + 1] = {name = "water", position = tile.position}
      end
      surface().set_tiles(water, false)
    end)

    after_each(function()
      surface().set_tiles(dry_tiles, false)
    end)

    it("leaves the squirrel where it is, with its loot and its fear, and the game goes on", function()
      record.carrying = {name = "iron-plate", count = 4}
      squirrels.on_hurt(record.entity, game.tick, game.players[1])
      local before = squirrels.snapshot(squirrel_id)

      assert.is_nil(population.relocate(squirrel_id, region_x, region_y, game.tick))

      assert.same(before, squirrels.snapshot(squirrel_id))
      squirrels.debug_advance_runtime(constants.squirrel_update_interval)
      assert.equal(record, storage.squirrels[squirrel_id])
      assert.equal("flee", record.mode)
      assert.is_true(record.entity.valid)
    end)
  end)
end)
