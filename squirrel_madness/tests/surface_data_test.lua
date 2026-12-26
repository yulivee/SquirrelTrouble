-- Behavioral tests for scripts/surface_data.lua. The game deletes and clears real surfaces that have a history,
-- so its own events start the removal.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local retaliation = require("scripts.retaliation.module")
local squirrels = require("scripts.squirrels.module")
local stash_ops = require("scripts.squirrels.stash")
local surface_data = require("scripts.surface_data")

local POSITION = {x = 5, y = 5}
local MISSING_SURFACE_INDEX = 9999
local DEATHS = 3

describe("surface data", function()
  local created_surfaces ---@type LuaSurface[]

  ---@param name string
  ---@return LuaSurface
  local function create_surface(name)
    local surface = game.create_surface(name, {width = 64, height = 64} --[[@as MapGenSettings]])
    created_surfaces[#created_surfaces + 1] = surface
    surface.request_to_generate_chunks({0, 0}, 1)
    surface.force_generate_chunk_requests()
    local tiles = {}
    for x = -32, 31 do
      for y = -32, 31 do
        tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
      end
    end
    surface.set_tiles(tiles, true)
    for _, entity in ipairs(surface.find_entities()) do
      if entity.valid then
        entity.destroy()
      end
    end
    return surface
  end

  -- The history that needs no entity, so it can also belong to a surface that does not exist.
  ---@param surface_index integer
  local function add_history(surface_index)
    regions.note_squirrel_death(surface_index, POSITION, DEATHS)
    retaliation.state(surface_index, 1).recent_incidents = {
      {incident_id = 1, tick = game.tick, severity = 5, kind = "death"}
    }
    storage.seeded_chunks[surface_index] = {["0,0"] = true}
    storage.squirrel_region_activity[surface_index] = {["0,0"] = {grief_until_tick = game.tick + 5000}}
    storage.squirrel_target_cooldowns[surface_index .. ":chest:5,5"] = game.tick + 5000
    storage.region_refresh_enqueued[surface_index .. ":0:0"] = true
    table.insert(storage.region_refresh_queue, {surface_index = surface_index, region_x = 0, region_y = 0})
    table.insert(storage.pending_entity_replacements, {
      surface_index = surface_index,
      position = {x = 10, y = 10},
      name = constants.names.nut_tree_harvested,
      due_tick = game.tick + 5
    })
  end

  ---@param surface LuaSurface
  ---@return integer
  local function add_squirrel_with_loot(surface)
    local squirrel_id = squirrels.debug_spawn_squirrel(surface.index, POSITION)
    ---@cast squirrel_id -?
    local record = storage.squirrels[squirrel_id]
    record.carrying = {name = "iron-plate", count = 3, quality = "normal"}
    assert.is_not_nil(stash_ops.ensure_stash(record, record.carrying, POSITION))
    return squirrel_id
  end

  -- Names every table that still has an entry of the surface.
  ---@param surface_index integer
  ---@return string[]
  local function tables_with_data(surface_index)
    local names = {}
    for name, value in pairs(storage) do
      if type(value) == "table" and name:sub(1, 2) ~= "__" then
        local found = name:find("^squirrel_") and type(value[surface_index]) == "table"
          and value[surface_index].surface_index == nil
          or name == "regions" and value[surface_index] ~= nil
          or name == "seeded_chunks" and value[surface_index] ~= nil
        for key, entry in pairs(value) do
          found = found
            or type(key) == "string" and key:find("^" .. surface_index .. ":") ~= nil
            or type(entry) == "table" and entry.surface_index == surface_index
        end
        if found then
          names[#names + 1] = name
        end
      end
    end
    table.sort(names)
    return names
  end

  ---@param surface_index integer
  ---@return integer
  local function noted_deaths(surface_index)
    local region = (storage.regions[surface_index] or {})["0,0"]
    return region and #region.squirrel_death_events or 0
  end

  before_each(function()
    created_surfaces = {}
  end)

  after_each(function()
    for _, surface in ipairs(created_surfaces) do
      if surface.valid then
        game.delete_surface(surface)
      end
    end
    surface_data.remove(MISSING_SURFACE_INDEX)
  end)

  it("does not pass the history of a deleted surface on to a new one", function()
    async(1000)
    local deleted = create_surface("deleted")
    local kept = create_surface("kept")
    local index = deleted.index
    local lost_id = add_squirrel_with_loot(deleted)
    local kept_id = add_squirrel_with_loot(kept)
    add_history(index)
    add_history(kept.index)
    game.delete_surface(deleted)

    after_ticks(2, function()
      assert.is_false(deleted.valid)
      assert.same({}, tables_with_data(index))
      assert.is_nil(storage.squirrels[lost_id])

      local new = create_surface("new")
      assert.equal(index, new.index)
      assert.equal(0, noted_deaths(index))

      assert.is_not_nil(storage.squirrels[kept_id])
      assert.is_true(noted_deaths(kept.index) > 0)
      assert.equal(5, storage.squirrel_retaliation[kept.index .. ":1"].total_severity)
      assert.is_not_nil(storage.seeded_chunks[kept.index])

      after_ticks(constants.squirrel_cleanup_interval + 100, function()
        assert.equal(0, new.count_entities_filtered({name = {"item-on-ground", constants.names.nut_tree_harvested}}))
        done()
      end)
    end)
  end)

  it("removes the history of a cleared surface", function()
    async(100)
    local cleared = create_surface("cleared")
    add_squirrel_with_loot(cleared)
    add_history(cleared.index)
    cleared.clear()

    after_ticks(2, function()
      assert.is_true(cleared.valid)
      assert.same({}, tables_with_data(cleared.index))
      done()
    end)
  end)

  it("removes the data of a surface that was deleted before this version", function()
    local kept = create_surface("kept")
    add_history(kept.index)
    local before = tables_with_data(kept.index)
    add_history(MISSING_SURFACE_INDEX)
    assert.is_true(#tables_with_data(MISSING_SURFACE_INDEX) >= 7)

    surface_data.remove_of_missing_surfaces()

    assert.same({}, tables_with_data(MISSING_SURFACE_INDEX))
    assert.same(before, tables_with_data(kept.index))
    assert.is_true(noted_deaths(kept.index) > 0)
  end)

  it("handles a surface that is cleared before the storage of the mod exists", function()
    local handler = script.get_event_handler(defines.events.on_surface_cleared) ---@type any
    local regions_before, retaliation_before = storage.regions, storage.squirrel_retaliation
    storage.regions, storage.squirrel_retaliation = nil, nil

    local ok, message = pcall(handler, {surface_index = MISSING_SURFACE_INDEX})

    storage.regions, storage.squirrel_retaliation = regions_before, retaliation_before
    assert.is_true(ok, message)
  end)

  it("lets the engineer stand on the surface while it is deleted", function()
    async(1000)
    local player = game.players[1]
    local position, surface = player.physical_position, player.physical_surface
    local deleted = create_surface("deleted")
    local index = deleted.index
    add_squirrel_with_loot(deleted)
    player.teleport({0, 0}, deleted)

    after_ticks(20, function()
      game.delete_surface(deleted)
      after_ticks(700, function()
        player.teleport(position, surface)
        assert.same({}, tables_with_data(index))
        done()
      end)
    end)
  end)
end)
