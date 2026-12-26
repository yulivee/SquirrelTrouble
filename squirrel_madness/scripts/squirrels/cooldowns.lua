-- How long squirrels wait: before they come back to a target, and between two thefts.

local constants = require("scripts.constants")
local state_ops = require("scripts.squirrels.state")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

---@param entity LuaEntity
---@param tick integer
---@return boolean?
local function target_is_on_cooldown(entity, tick)
  local until_tick = storage_ops.get_target_cooldowns()[target_ops.target_key(entity)]
  return until_tick and until_tick > tick
end

---@param entity LuaEntity
---@param tick integer
local function note_target_cooldown(entity, tick)
  storage_ops.get_target_cooldowns()[target_ops.target_key(entity)] = tick + constants.squirrel_target_cooldown
end

---@param tick integer
local function forget_expired_targets(tick)
  local target_cooldowns = storage_ops.get_target_cooldowns()
  for key, until_tick in pairs(target_cooldowns) do
    if until_tick <= tick then
      target_cooldowns[key] = nil
    end
  end
end

---@param record SquirrelRecord
---@return RegionActivity
local function region_from_record(record)
  return state_ops.get_region_activity(record.surface_index, record.region_x, record.region_y)
end

---@param record SquirrelRecord
---@param tick integer
---@return boolean
local function theft_is_available(record, tick)
  if tick < (record.last_action_tick + constants.squirrel_action_cooldown) then
    return false
  end

  local activity = region_from_record(record)
  return tick >= (activity.last_theft_tick + constants.squirrel_region_action_cooldown)
end

-- From now on, the squirrel and its region wait before the next theft.
---@param record SquirrelRecord
---@param tick integer
local function note_theft(record, tick)
  record.last_action_tick = tick
  region_from_record(record).last_theft_tick = tick
end

return {
  target_is_on_cooldown = target_is_on_cooldown,
  note_target_cooldown = note_target_cooldown,
  forget_expired_targets = forget_expired_targets,
  theft_is_available = theft_is_available,
  note_theft = note_theft
}
