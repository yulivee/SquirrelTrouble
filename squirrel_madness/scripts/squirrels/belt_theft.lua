-- A squirrel rides a belt to inspect it or to steal from it.

local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local belt_ops = require("scripts.squirrels.belt")
local carrying_ops = require("scripts.squirrels.carrying")
local cooldowns = require("scripts.squirrels.cooldowns")
local feeder_visit = require("scripts.squirrels.feeder_visit")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local render_ops = require("scripts.squirrels.render")
local state_ops = require("scripts.squirrels.state")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")
local variant_ops = require("scripts.squirrels.variant")

-- Reads record.intent, where nil means "steal", and the item and the line of record.target, so set
-- them first. Returns the entity in its inspection or theft pose.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param tick integer
---@return LuaEntity
local function start_belt_block(record, entity, belt_entity, tick)
  local intent = record.intent or "steal"
  local target = target_ops.serialize_target(belt_entity, "belt", record.target and record.target.item_name or nil, 1) --[[@as SquirrelTarget]]
  target.line_index = record.target and record.target.line_index or 1
  entity = modes.begin(record, entity, "blocking", intent, target)
  record.blocking_until_tick = tick + (
    intent == "inspect"
      and constants.squirrel_belt_inspect_duration
      or constants.squirrel_belt_block_duration
  )
  record.action_due_tick = intent == "inspect" and record.blocking_until_tick or tick
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  belt_ops.begin_belt_ride(record, entity, belt_entity, tick)
  movement_ops.stop_entity(entity)
  render_ops.sync_render(record, entity)
  return entity
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function finish_belt_inspection(record, entity, tick)
  local belt_entity = target_ops.resolve_target_reference(record.surface_index, record.target)
  if belt_entity then
    cooldowns.note_target_cooldown(belt_entity, tick)
  end

  modes.send_home(record, entity, tick)
end

-- Without loot, the squirrel can take any quality. Loot from a save of an older version has no
-- quality and is normal.
---@param record SquirrelRecord
---@return string?
local function loot_quality(record)
  return record.carrying and (record.carrying.quality or "normal") or nil
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function wait_for_next_grab(record, entity, tick)
  record.intent = "steal"
  record.action_due_tick = tick + constants.squirrel_belt_grab_interval
  movement_ops.stop_entity(entity)
end

-- How long the squirrel reaches out before it grabs.
local REACH_TICKS = 5

-- The squirrel grabs only in ticks that are multiples of squirrel_update_interval, so the next grab can be
-- later than action_due_tick.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
---@return string
local function theft_pose(record, entity, tick)
  local due_tick = math.max(record.action_due_tick, tick)
  local next_grab_tick = math.ceil(due_tick / constants.squirrel_update_interval) * constants.squirrel_update_interval
  if tick >= next_grab_tick - REACH_TICKS then
    return constants.names.squirrel_belt_reaching
  end
  if entity.name == constants.names.squirrel_belt_holding and tick < record.action_due_tick then
    return constants.names.squirrel_belt_holding
  end
  return constants.names.squirrel_belt_crouching
end

-- Call it in every tick, after advance_active_belt_riders, which removes the rides that have ended.
---@param tick integer
local function update_theft_poses(tick)
  for squirrel_id in pairs(storage_ops.get_active_belt_riders()) do
    local record, entity = storage_ops.find_squirrel(squirrel_id)
    if record and entity and record.intent ~= "inspect" then
      local pose = theft_pose(record, entity, tick)
      if entity.name ~= pose then
        movement_ops.stop_entity(variant_ops.ensure_entity_variant(record, pose))
      end
    end
  end
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param tick integer
local function finish_theft(record, entity, belt_entity, tick)
  cooldowns.note_target_cooldown(belt_entity, tick)
  modes.start_retreat(record, entity, tick)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param feeder LuaEntity
---@param tick integer
local function leave_protected_belt(record, entity, belt_entity, feeder, tick)
  cooldowns.note_target_cooldown(belt_entity, tick)
  if record.carrying then
    modes.start_retreat(record, entity, tick)
  else
    feeder_visit.start_feeder_visit(record, entity, feeder, tick)
  end
end

-- The item is gone from the belt, for example because an inserter took it. The squirrel reaches into an
-- underground belt beside it, or walks to another belt and continues there with the full time. With loot, it
-- does not walk to another belt when its time is over.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param tick integer
local function look_for_item_nearby(record, entity, belt_entity, tick)
  local report = state_ops.region_report(record.surface_index, record.region_x, record.region_y, tick)
  local replacement = targeting.find_nearby_belt_target(
    record,
    record.state,
    report,
    tick,
    entity.position,
    record.target.item_name --[[@as string]],
    loot_quality(record)
  )
  if replacement and replacement.entity.type == "underground-belt" then
    record.target = replacement
    wait_for_next_grab(record, entity, tick)
  elseif replacement and not (record.carrying and tick >= (record.blocking_until_tick or tick)) then
    modes.start_target_run(record, entity, replacement, "steal", tick)
  elseif record.carrying then
    finish_theft(record, entity, belt_entity, tick)
  else
    modes.send_home(record, entity, tick)
  end
end

-- Returns false when the belt has no item that the squirrel can take.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param item_name string
---@param capacity integer
---@param tick integer
---@return boolean
local function grab_items(record, entity, belt_entity, item_name, capacity, tick)
  local count = math.min(constants.squirrel_belt_grab_amount, capacity)
  local removed, quality = belt_ops.remove_belt_item(belt_entity, item_name, count, loot_quality(record))
  if removed <= 0 then
    return false
  end

  local is_first_grab = not record.carrying
  carrying_ops.set_carrying(record, entity, item_name, removed, quality)
  if is_first_grab then
    cooldowns.note_theft(record, tick)
  end
  return true
end

-- One grab. Then the squirrel waits for the next grab, retreats, goes home, or visits a feeder.
-- Can replace the entity, so callers must read record.entity afterwards.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function perform_belt_theft(record, entity, tick)
  local belt_entity = target_ops.resolve_target_reference(record.surface_index, record.target)
  local item_name = record.target and record.target.item_name
  if not (belt_entity and item_name) then
    if record.carrying then
      modes.start_retreat(record, entity, tick)
    else
      modes.send_home(record, entity, tick)
    end
    return
  end

  local feeder = feeders.find_protecting_feeder(record.surface_index, belt_entity.position)
  if feeder then
    leave_protected_belt(record, entity, belt_entity, feeder, tick)
    return
  end

  -- Another squirrel of the region can have stolen since this one set out.
  if not record.carrying and not cooldowns.theft_is_available(record, tick) then
    modes.send_home(record, entity, tick)
    return
  end

  local capacity = carrying_ops.carrying_remaining_capacity(record, item_name)
  if capacity <= 0 then
    finish_theft(record, entity, belt_entity, tick)
    return
  end

  if not grab_items(record, entity, belt_entity, item_name, capacity, tick) then
    look_for_item_nearby(record, entity, belt_entity, tick)
    return
  end

  if carrying_ops.carrying_remaining_capacity(record, item_name) <= 0 or tick >= (record.blocking_until_tick or tick) then
    finish_theft(record, entity, belt_entity, tick)
    return
  end

  if record.belt_ride then
    entity = variant_ops.ensure_entity_variant(record, constants.names.squirrel_belt_holding) or entity
  end
  wait_for_next_grab(record, entity, tick)
end

return {
  start_belt_block = start_belt_block,
  update_theft_poses = update_theft_poses,
  finish_belt_inspection = finish_belt_inspection,
  perform_belt_theft = perform_belt_theft
}
