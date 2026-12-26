local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local render_ops = require("scripts.squirrels.render")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

local replace_record_entity = record_ops.replace_record_entity
local direction_to_orientation = render_ops.direction_to_orientation
local destroy_render = render_ops.destroy_render
local sync_render = render_ops.sync_render
local get_squirrel_store = storage_ops.get_squirrel_store
local get_ignored_removals = storage_ops.get_ignored_removals
local resolve_entity_reference = target_ops.resolve_entity_reference

local function create_variant_entity(entity, name, orientation)
  local replacement = entity.surface.create_entity({
    name = name,
    position = entity.position,
    force = entity.force,
    create_build_effect_smoke = false,
    spawn_decorations = false
  })
  if not (replacement and replacement.valid) then
    return nil
  end

  replacement.health = math.min(entity.health or replacement.health, replacement.max_health or replacement.health)
  replacement.orientation = orientation
  return replacement
end

local function ensure_entity_variant(record, desired_name, direction)
  local entity = record and resolve_entity_reference(record.entity) or nil
  if not (record and entity and entity.valid) then
    return nil
  end

  if entity.name == desired_name then
    if direction ~= nil then
      entity.orientation = direction_to_orientation(direction)
    end
    return entity
  end

  destroy_render(record)

  -- The game always reports direction 0 for a unit, so only the orientation tells where the squirrel faces.
  local orientation = direction and direction_to_orientation(direction) or entity.orientation
  local replacement = create_variant_entity(entity, desired_name, orientation)
  if not replacement then
    return entity
  end

  if entity.unit_number then
    get_ignored_removals()[entity.unit_number] = true
  end

  replace_record_entity(record, replacement)
  entity.destroy()
  sync_render(record, replacement)
  return replacement
end

local function normalize_entity_variants()
  for _, record in pairs(get_squirrel_store()) do
    local entity = resolve_entity_reference(record.entity)
    if entity and entity.valid and entity.name == constants.names.squirrel_panicked then
      ensure_entity_variant(record, constants.names.squirrel)
    end
  end
end

local function should_ignore_removed_entity(entity)
  if not (entity and entity.unit_number) then
    return false
  end

  local ignored = get_ignored_removals()
  if not ignored[entity.unit_number] then
    return false
  end

  ignored[entity.unit_number] = nil
  return true
end

local M = {}

M.ensure_entity_variant = ensure_entity_variant
M.normalize_entity_variants = normalize_entity_variants
M.should_ignore_removed_entity = should_ignore_removed_entity

return M
