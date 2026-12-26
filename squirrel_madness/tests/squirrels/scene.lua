-- A quiet place with grass, where the squirrel tests plant a forest and put belts, chests, and feeders.

local regions = require("scripts.regions.module")

local M = {}

M.BELT_ORIGIN = {x = 1360, y = 144}
M.CHEST_ORIGIN = {x = 1424, y = 144}

local TREE_NAME = "tree-01"
local spawned_entities = {}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

---@param entity LuaEntity?
---@return LuaEntity?
local function track_entity(entity)
  if entity then
    spawned_entities[#spawned_entities + 1] = entity
  end

  return entity
end

---@param origin MapPosition
local function clear_origin(origin)
  local area = {{origin.x - 24, origin.y - 24}, {origin.x + 24, origin.y + 24}}
  for _, entity in ipairs(surface().find_entities_filtered({area = area})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

---@param origin MapPosition
local function prepare_origin(origin)
  surface().request_to_generate_chunks(origin, 2)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for x = origin.x - 24, origin.x + 24 do
    for y = origin.y - 24, origin.y + 24 do
      tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
    end
  end
  surface().set_tiles(tiles, true)
  clear_origin(origin)
end

local function reset_storage()
  storage.regions = {}
  storage.region_refresh_queue = {}
  storage.region_refresh_enqueued = {}
  storage.feeders = {}
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_stashes = {}
  storage.next_squirrel_stash_id = 1
  storage.squirrel_stashes_by_region = {}
  storage.squirrel_stash_target_counts = {}
  storage.squirrel_region_activity = {}
  storage.squirrel_target_cooldowns = {}
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_active_belt_riders = {}
  storage.squirrel_belt_block_counts = {}
end

function M.set_up()
  spawned_entities = {}
  surface().clear_pollution()
  reset_storage()
  prepare_origin(M.BELT_ORIGIN)
  prepare_origin(M.CHEST_ORIGIN)
end

function M.tear_down()
  for _, entity in ipairs(spawned_entities) do
    if entity.valid then
      entity.destroy()
    end
  end
  clear_origin(M.BELT_ORIGIN)
  clear_origin(M.CHEST_ORIGIN)
  surface().clear_pollution()
  reset_storage()
end

---@param count integer
---@param origin MapPosition
---@return LuaEntity[]
function M.spawn_forest(count, origin)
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

---@param region_x integer
---@param region_y integer
---@param spacing number
---@return LuaEntity[]
function M.fill_region_with_forest(region_x, region_y, spacing)
  local area = regions.region_area(region_x, region_y)
  local trees = {}

  for x = area.left_top.x + 4, area.right_bottom.x - 4, spacing do
    for y = area.left_top.y + 4, area.right_bottom.y - 4, spacing do
      trees[#trees + 1] = track_entity(surface().create_entity({
        name = TREE_NAME,
        position = {x = x, y = y}
      }))
    end
  end

  return trees
end

M.reset_storage = reset_storage
M.surface = surface
M.track_entity = track_entity

return M
