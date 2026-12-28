-- How a squirrel enters the world and how it leaves. Each way out has its own rule for the stolen loot.

local constants = require("scripts.constants")
local belt_ops = require("scripts.squirrels.belt")
local carrying_ops = require("scripts.squirrels.carrying")
local record_ops = require("scripts.squirrels.record")
local target_ops = require("scripts.squirrels.target")

-- The position becomes the home of the squirrel.
---@param surface LuaSurface
---@param position MapPosition
---@param region_x integer
---@param region_y integer
---@param tick integer
---@return SquirrelRecord?
local function spawn(surface, position, region_x, region_y, tick)
  local entity = surface.create_entity({
    name = constants.names.squirrel,
    position = position,
    force = record_ops.ensure_squirrel_force(),
    create_build_effect_smoke = false,
    spawn_decorations = false
  })
  return record_ops.create_record(entity, position, region_x, region_y, tick)
end

-- For a squirrel without a player near it. The loot goes into a stash, or on the ground when no stash can take it.
---@param record SquirrelRecord
---@param entity LuaEntity
local function put_away(record, entity)
  -- An item from its place on a belt is no loot, so it drops there.
  belt_ops.clear_belt_ride(record)
  carrying_ops.deposit_or_spill(record, entity)
  entity.destroy()
  record_ops.remove_record(record.squirrel_id)
end

-- For a squirrel that is killed or mined. The loot drops where it was.
---@param record SquirrelRecord
---@param entity LuaEntity
local function remove_killed(record, entity)
  carrying_ops.spill(record, entity.surface, entity.position)
  record_ops.remove_record(record.squirrel_id)
end

-- For a squirrel whose entity vanished without a removal event. LuaEntity.destroy() does not raise one unless the
-- caller passes raise_destroy, so a console command, another mod, or a deleted chunk can strand a record with loot
-- still on it. Stolen goods must be recoverable, so they drop at the home. They are lost only when the ground there
-- was deleted and no other ground is near.
---@param record SquirrelRecord
local function remove_vanished(record)
  -- An item from its place on a belt is no loot, so it drops there.
  belt_ops.clear_belt_ride(record)
  local surface = game.surfaces[record.surface_index]
  if surface and surface.valid then
    carrying_ops.spill(record, surface, record.home_position)
  end
  record_ops.remove_record(record.squirrel_id)
end

-- For a surface that is gone, and for debug commands. The loot goes with the squirrel.
---@param record SquirrelRecord
---@return boolean had_entity
local function discard(record)
  local entity = target_ops.resolve_entity_reference(record.entity)
  if entity then
    entity.destroy()
  end
  record.carrying = nil
  record_ops.remove_record(record.squirrel_id)
  return entity ~= nil
end

return {
  spawn = spawn,
  put_away = put_away,
  remove_killed = remove_killed,
  remove_vanished = remove_vanished,
  discard = discard
}
