-- A squirrel steals from a chest.

local carrying_ops = require("scripts.squirrels.carrying")
local cooldowns = require("scripts.squirrels.cooldowns")
local modes = require("scripts.squirrels.modes")
local target_ops = require("scripts.squirrels.target")

local set_carrying = carrying_ops.set_carrying
local note_target_cooldown = cooldowns.note_target_cooldown
local note_theft = cooldowns.note_theft
local theft_is_available = cooldowns.theft_is_available
local send_home = modes.send_home
local start_retreat = modes.start_retreat
local resolve_target_reference = target_ops.resolve_target_reference

-- The whole theft in one call. Afterwards the squirrel retreats with its loot, or it goes home.
-- Can replace the entity, so callers must read record.entity afterwards.
local function perform_chest_theft(record, entity, tick)
  local chest = resolve_target_reference(record.surface_index, record.target)
  local item_name = record.target and record.target.item_name
  local count = (record.target and record.target.count) or 1
  if not (chest and chest.valid and item_name) then
    send_home(record, entity, tick)
    return false
  end

  local inventory = chest.get_inventory(defines.inventory.chest)
  if not (inventory and inventory.valid) then
    send_home(record, entity, tick)
    return false
  end

  -- Another squirrel of the region can have stolen since this one set out.
  if not theft_is_available(record, tick) then
    send_home(record, entity, tick)
    return false
  end

  local removed, quality = 0, nil
  for _, item in ipairs(inventory.get_contents()) do
    if item.name == item_name then
      quality = item.quality
      removed = inventory.remove({name = item_name, count = count, quality = quality})
      break
    end
  end
  if removed <= 0 then
    send_home(record, entity, tick)
    return false
  end

  set_carrying(record, entity, item_name, removed, quality)
  note_theft(record, tick)
  note_target_cooldown(chest, tick)
  start_retreat(record, entity, tick)
  return true
end

return {
  perform_chest_theft = perform_chest_theft
}
