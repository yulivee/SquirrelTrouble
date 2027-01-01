-- Everything that the mod stores. A new table or number needs only one line here.

local storage_lib = {}

-- What happens to the entries of a surface that is gone. A new surface can get the same index.

-- The key is the surface index.
---@param name string
---@param is_gone fun(surface_index: integer): boolean
local function drop_by_key(name, is_gone)
  for surface_index in pairs(storage[name]) do
    if is_gone(surface_index) then
      storage[name][surface_index] = nil
    end
  end
end

-- The key starts with the surface index and a colon. A target cooldown can also have a unit number as its key.
---@param name string
---@param is_gone fun(surface_index: integer): boolean
local function drop_by_key_start(name, is_gone)
  for key in pairs(storage[name]) do
    local surface_index = tonumber(string.match(key, "^(%d+):")) --[[@as integer?]]
    if surface_index and is_gone(surface_index) then
      storage[name][key] = nil
    end
  end
end

-- The table is a list, and each entry has a surface_index.
---@param name string
---@param is_gone fun(surface_index: integer): boolean
local function drop_from_list(name, is_gone)
  local kept = {}
  for _, entry in ipairs(storage[name]) do
    if not is_gone(entry.surface_index) then
      kept[#kept + 1] = entry
    end
  end
  storage[name] = kept
end

-- The entries have no surface, or the module that writes them also drops them.
local function keep() end

---@type table<string, fun(name: string, is_gone: fun(surface_index: integer): boolean)>
local TABLES = {
  regions = drop_by_key,
  seeded_chunks = drop_by_key,
  saplings = keep,
  harvested_nut_trees = keep,
  pending_entity_replacements = drop_from_list,
  force_tutorials = keep,
  feeders = keep,
  squirrels = keep,
  squirrel_stashes = drop_by_key,
  squirrel_region_activity = drop_by_key,
  squirrel_target_cooldowns = drop_by_key_start,
  squirrel_region_index = drop_by_key,
  squirrel_entity_index = keep,
  squirrel_stashes_by_region = drop_by_key,
  squirrel_stash_target_counts = keep,
  squirrel_damage_attribution = keep,
  squirrel_incidents = keep,
  squirrel_retaliation = drop_by_key_start,
  squirrel_retaliation_feedback = keep,
  region_refresh_queue = drop_from_list,
  region_refresh_enqueued = drop_by_key_start,
  player_region_centers = keep,
  survey_station_overlays = keep,
  feeder_selection_overlays = keep,
  squirrel_selection_overlays = keep,
  squirrel_selection_locks = keep,
  squirrel_active_belt_riders = keep
}

local NUMBERS = {
  version = 8,
  last_refresh_tick = 0,
  next_sapling_id = 1,
  next_harvested_nut_tree_id = 1,
  next_squirrel_id = 1,
  next_squirrel_stash_id = 1,
  next_squirrel_incident_id = 1,
  squirrel_last_cleanup_tick = 0
}

-- Old saves still have these keys.
local REMOVED = {
  "squirrel_region_targets",
  "survey_station_panels",
  "squirrel_selection_panels",
  "squirrel_step_feedback",
  "squirrel_ignored_removals",
  "squirrel_belt_block_counts"
}

function storage_lib.ensure()
  for name in pairs(TABLES) do
    storage[name] = storage[name] or {}
  end
  for name, first_value in pairs(NUMBERS) do
    storage[name] = storage[name] or first_value
  end
  for _, name in ipairs(REMOVED) do
    storage[name] = nil
  end
end

---@param is_gone fun(surface_index: integer): boolean
function storage_lib.drop_surfaces(is_gone)
  for name, drop in pairs(TABLES) do
    drop(name, is_gone)
  end
end

return storage_lib
