local squirrels = require("scripts.squirrels.module")

local surface_data = {}

local TABLES_BY_SURFACE = {
  "regions",
  "seeded_chunks",
  "squirrel_region_activity",
  "squirrel_region_index",
  "squirrel_stashes",
  "squirrel_stashes_by_region"
}

-- Their keys start with the surface index and a colon. A target cooldown can also have a unit number as its key.
local TABLES_WITH_SURFACE_IN_KEY = {
  "region_refresh_enqueued",
  "squirrel_retaliation",
  "squirrel_target_cooldowns"
}

local LISTS_WITH_SURFACE = {
  "pending_entity_replacements",
  "region_refresh_queue"
}

---@param is_gone fun(surface_index: integer): boolean
local function remove_data(is_gone)
  -- First, because this also cleans the counts of belts and stashes.
  squirrels.remove_records_by_surface(is_gone)

  for _, name in ipairs(TABLES_BY_SURFACE) do
    for surface_index in pairs(storage[name]) do
      if is_gone(surface_index) then
        storage[name][surface_index] = nil
      end
    end
  end

  for _, name in ipairs(TABLES_WITH_SURFACE_IN_KEY) do
    for key in pairs(storage[name]) do
      local surface_index = tonumber(string.match(key, "^(%d+):")) --[[@as integer?]]
      if surface_index and is_gone(surface_index) then
        storage[name][key] = nil
      end
    end
  end

  for _, name in ipairs(LISTS_WITH_SURFACE) do
    local kept = {}
    for _, entry in ipairs(storage[name]) do
      if not is_gone(entry.surface_index) then
        kept[#kept + 1] = entry
      end
    end
    storage[name] = kept
  end
end

-- A new surface can get the index of a deleted one, and would start with its history.
---@param surface_index integer
function surface_data.remove(surface_index)
  remove_data(function(index)
    return index == surface_index
  end)
end

function surface_data.remove_of_missing_surfaces()
  remove_data(function(index)
    return game.surfaces[index] == nil
  end)
end

return surface_data
