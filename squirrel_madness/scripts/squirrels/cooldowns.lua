-- How long squirrels wait: before they come back to a target, and between two thefts.

local constants = require("scripts.constants")
local state_ops = require("scripts.squirrels.state")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

local get_region_activity = state_ops.get_region_activity
local get_target_cooldowns = storage_ops.get_target_cooldowns
local target_key = target_ops.target_key

local function target_is_on_cooldown(entity, tick)
  local until_tick = get_target_cooldowns()[target_key(entity)]
  return until_tick and until_tick > tick
end

local function note_target_cooldown(entity, tick)
  get_target_cooldowns()[target_key(entity)] = tick + constants.squirrel_target_cooldown
end

local function region_from_record(record)
  return get_region_activity(record.surface_index, record.region_x, record.region_y)
end

local function theft_is_available(record, tick)
  if tick < (record.last_action_tick + constants.squirrel_action_cooldown) then
    return false
  end

  local activity = region_from_record(record)
  return tick >= (activity.last_theft_tick + constants.squirrel_region_action_cooldown)
end

-- From now on, the squirrel and its region wait before the next theft.
local function note_theft(record, tick)
  record.last_action_tick = tick
  region_from_record(record).last_theft_tick = tick
end

return {
  target_is_on_cooldown = target_is_on_cooldown,
  note_target_cooldown = note_target_cooldown,
  theft_is_available = theft_is_available,
  note_theft = note_theft
}
