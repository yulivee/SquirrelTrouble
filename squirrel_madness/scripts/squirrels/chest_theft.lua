-- A squirrel steals from a chest.

local constants = require("scripts.constants")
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

-- Takes items of one quality: the first that it finds. Returns the count and the quality.
local function take_item(inventory, item_name, count)
  for _, item in ipairs(inventory.get_contents()) do
    if item.name == item_name then
      return inventory.remove({name = item_name, count = count, quality = item.quality}), item.quality
    end
  end

  return 0
end

-- The whole theft in one call. Afterwards the squirrel retreats with its loot, or it goes home.
-- Can replace the entity, so callers must read record.entity afterwards.
local function perform_chest_theft(record, entity, tick)
  local chest = resolve_target_reference(record.surface_index, record.target)
  local inventory = chest and chest.get_inventory(defines.inventory.chest)
  -- Squirrels do not steal from a forest stash, but one from an old save can still be on its way to it.
  local is_stash = chest and chest.name == constants.names.stash
  -- Another squirrel of the region can have stolen since this one set out.
  if is_stash or not (inventory and theft_is_available(record, tick)) then
    send_home(record, entity, tick)
    return
  end

  local item_name = record.target.item_name
  local removed, quality = take_item(inventory, item_name, record.target.count or 1)
  if removed <= 0 then
    send_home(record, entity, tick)
    return
  end

  set_carrying(record, entity, item_name, removed, quality)
  note_theft(record, tick)
  note_target_cooldown(chest, tick)
  start_retreat(record, entity, tick)
end

return {
  perform_chest_theft = perform_chest_theft
}
