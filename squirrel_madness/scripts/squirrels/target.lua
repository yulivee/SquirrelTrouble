local position_ops = require("scripts.squirrels.position")

local M = {}

-- For the filter of a search.
M.BELT_TYPE_LIST = {"transport-belt", "underground-belt", "splitter"}

M.BELT_TYPES = {} ---@type table<string, true>
for _, belt_type in ipairs(M.BELT_TYPE_LIST) do
  M.BELT_TYPES[belt_type] = true
end

-- The storage key of a target entity, for target cooldowns.
---@param entity LuaEntity
---@return string
function M.target_key(entity)
  if entity.unit_number then
    return tostring(entity.unit_number)
  end

  return entity.surface.index .. ":" .. entity.name .. ":" .. position_ops.round_key(entity.position)
end

---@param entity LuaEntity?
---@return LuaEntity?
function M.resolve_entity_reference(entity)
  if not (entity and entity.valid) then
    return nil
  end

  return entity
end

---@alias SquirrelTargetType "belt"|"chest"|"feeder"|"stash"

---@class SquirrelTarget
---@field target_type SquirrelTargetType
---@field entity LuaEntity
---@field unit_number integer?
---@field name string
---@field position MapPosition.struct
---@field item_name string?
---@field count integer
---@field line_index integer? the transport line of the item on a belt
---@field score number? how much the squirrel likes the target, while it compares targets

---@param entity LuaEntity?
---@param target_type SquirrelTargetType
---@param item_name string?
---@param count integer?
---@return SquirrelTarget?
function M.serialize_target(entity, target_type, item_name, count)
  if not (entity and entity.valid) then
    return nil
  end

  return {
    target_type = target_type,
    entity = entity,
    unit_number = entity.unit_number,
    name = entity.name,
    position = position_ops.clone(entity.position),
    item_name = item_name,
    count = count or 1
  }
end

---@param surface_index integer
---@param target SquirrelTarget?
---@return LuaEntity?
function M.resolve_target_reference(surface_index, target)
  if not target then
    return nil
  end

  local entity = M.resolve_entity_reference(target.entity)
  if entity then
    return entity
  end

  local surface = game.surfaces[surface_index]
  if not surface then
    return nil
  end

  local matches = surface.find_entities_filtered({
    position = target.position,
    name = target.name,
    limit = 1
  })

  return matches[1]
end

local NAME_BY_OLD_FEEDER_NAME = {
  ["squirrel-feeder-empty"] = "squirrel-feeder",
  ["steel-squirrel-feeder-empty"] = "steel-squirrel-feeder"
}

-- For saves from when an empty feeder was its own entity. The game raises an error for a search with an old name.
function M.rename_old_feeders()
  for _, record in pairs(storage.squirrels) do
    for _, target in pairs({record.target, record.excursion_target}) do
      target.name = NAME_BY_OLD_FEEDER_NAME[target.name] or target.name
    end
  end
end

return M
