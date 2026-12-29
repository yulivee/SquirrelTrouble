local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local render_ops = require("scripts.squirrels.render")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

---@param entity LuaEntity
---@param name string
---@param orientation number
---@return LuaEntity?
local function create_variant_entity(entity, name, orientation)
  -- Set the initial facing before rendering. Writing orientation after creation
  -- eases the sprite toward it from north at the unit's normal turning speed.
  local replacement = entity.surface.create_entity({
    name = name,
    position = entity.position,
    direction = render_ops.orientation_to_direction(orientation),
    force = entity.force,
    quality = entity.quality,
    create_build_effect_smoke = false,
    spawn_decorations = false
  })
  if not (replacement and replacement.valid) then
    return nil
  end

  replacement.health = math.min(entity.health or replacement.health --[[@as number]], replacement.max_health or replacement.health)
  replacement.orientation = orientation
  return replacement
end

-- A player who has selected the old entity gets the new one.
---@param entity LuaEntity
---@param replacement LuaEntity
local function move_selection(entity, replacement)
  for _, player in ipairs(game.connected_players) do
    if player.selected == entity then
      player.selected = replacement
    end
  end
end

---@param record SquirrelRecord?
---@param desired_name string
---@param direction defines.direction?
---@return LuaEntity?
local function ensure_entity_variant(record, desired_name, direction)
  local entity = record and target_ops.resolve_entity_reference(record.entity) or nil
  if not (record and entity and entity.valid) then
    return nil
  end

  if entity.name == desired_name then
    if direction ~= nil then
      entity.orientation = render_ops.direction_to_orientation(direction)
    end
    return entity
  end

  render_ops.destroy_render(record)

  -- The game always reports direction 0 for a unit, so only the orientation tells where the squirrel faces.
  local orientation = direction and render_ops.direction_to_orientation(direction) or entity.orientation
  local replacement = create_variant_entity(entity, desired_name, orientation)
  if not replacement then
    return entity
  end

  record_ops.replace_record_entity(record, replacement)
  move_selection(entity, replacement)
  entity.destroy()
  render_ops.sync_render(record, replacement)
  return replacement
end

local function normalize_entity_variants()
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local entity = target_ops.resolve_entity_reference(record.entity)
    if entity and entity.valid and entity.name == constants.names.squirrel_panicked then
      ensure_entity_variant(record, constants.names.squirrel)
    end
  end
end

local M = {}

M.ensure_entity_variant = ensure_entity_variant
M.normalize_entity_variants = normalize_entity_variants

return M
