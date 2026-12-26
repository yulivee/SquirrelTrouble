local position_ops = require("scripts.squirrels.position")

local M = {}

M.BELT_TYPES = {
  ["transport-belt"] = true,
  ["underground-belt"] = true,
  splitter = true
}

-- The storage key of a target entity, for target cooldowns and belt block counts.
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

---@param unit_number integer?
---@return LuaEntity?
function M.resolve_entity_by_unit_number(unit_number)
  if not unit_number then
    return nil
  end

  return game.get_entity_by_unit_number(unit_number)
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

  entity = M.resolve_entity_by_unit_number(target.unit_number)
  if entity and entity.valid then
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

return M
