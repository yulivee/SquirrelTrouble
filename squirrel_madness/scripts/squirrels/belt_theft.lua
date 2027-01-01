-- A squirrel sits on a belt and rides along: it inspects the belt, or it steals from it.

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
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")

-- Without loot, the squirrel can take any quality. Loot from a save of an older version has no
-- quality and is normal.
---@param record SquirrelRecord
---@return string?
local function loot_quality(record)
  return record.carrying and (record.carrying.quality or "normal") or nil
end

-- Another squirrel of the region can have stolen since this one set out, or a feeder now protects the belt.
---@param record SquirrelRecord
---@param belt_entity LuaEntity
---@param tick integer
---@return boolean
local function may_steal(record, belt_entity, tick)
  return (record.carrying ~= nil or cooldowns.theft_is_available(record, tick))
    and not feeders.find_protecting_feeder(record.surface_index, belt_entity.position)
end

-- The first loot starts the wait for the next theft.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param item_name string
---@param count integer
---@param quality string?
---@param tick integer
local function take_loot(record, entity, item_name, count, quality, tick)
  local is_first = not record.carrying
  carrying_ops.set_carrying(record, entity, item_name, count, quality)
  if is_first then
    cooldowns.note_theft(record, tick)
  end
end

-- The squirrel can give back the ammo or durability of an item, but no other extra data, such as the equipment in an
-- armor.
---@param stack LuaItemStack
---@return boolean
local function can_be_given_back(stack)
  return stack.item == nil or (stack.is_ammo or stack.is_tool) and not stack.grid
end

-- The place of the item that a thief wants, or a free place when the belt has none or the thief may not steal now.
---@param record SquirrelRecord
---@param belt_entity LuaEntity
---@param line_index integer
---@param tick integer
---@return BeltPlace?
local function place_for_thief(record, belt_entity, line_index, tick)
  local item_name = record.target.item_name
  local capacity = item_name and carrying_ops.carrying_remaining_capacity(record, item_name) or 0
  local quality = loot_quality(record)
  local wanted = may_steal(record, belt_entity, tick) and belt_ops.item_place(belt_entity, line_index, function(stack)
    return stack.name == item_name and (not quality or stack.quality.name == quality) and stack.count <= capacity
  end)
  return wanted or belt_ops.free_place(belt_entity, line_index)
end

-- A free place, or the place of an item only when the belt has none.
---@param record SquirrelRecord
---@param belt_entity LuaEntity
---@param line_index integer
---@return BeltPlace?
local function place_for_visitor(record, belt_entity, line_index)
  return belt_ops.free_place(belt_entity, line_index)
    or not record.carrying and belt_ops.item_place(belt_entity, line_index, can_be_given_back)
    or nil
end

-- The squirrel takes the item in its place. Only for a thief it is loot. Every other squirrel puts it back when it
-- leaves.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param tick integer
local function sit_down(record, entity, belt_entity, tick)
  local line_index = record.target.line_index or 1
  local place ---@type BeltPlace?
  local item_from_place ---@type CarriedItems?
  if record.intent == "steal" then
    place = place_for_thief(record, belt_entity, line_index, tick)
    if place and place.stack then
      take_loot(record, entity, place.stack.name, place.stack.count, place.stack.quality.name, tick)
    end
  else
    place = place_for_visitor(record, belt_entity, line_index)
    item_from_place = place and place.stack and carrying_ops.copy_items(place.stack) or nil
  end

  if place and place.stack then
    place.stack.clear()
  end
  belt_ops.begin_belt_ride(record, entity, belt_entity, place, item_from_place)
end

-- Reads record.intent, where nil means "steal", and the item and the line of record.target, so set
-- them first. Returns the current entity, because the squirrel now has its sitting variant.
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
  sit_down(record, entity, belt_entity, tick)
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

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function wait_for_next_grab(record, entity, tick)
  record.intent = "steal"
  record.action_due_tick = tick + constants.squirrel_belt_grab_interval
  movement_ops.stop_entity(entity)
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

  take_loot(record, entity, item_name, removed, quality, tick)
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

  local has_hopped_off = record.belt_ride and record.belt_ride.has_hopped_off
  if has_hopped_off or carrying_ops.carrying_remaining_capacity(record, item_name) <= 0 or tick >= (record.blocking_until_tick or tick) then
    finish_theft(record, entity, belt_entity, tick)
    return
  end

  wait_for_next_grab(record, entity, tick)
end

return {
  start_belt_block = start_belt_block,
  finish_belt_inspection = finish_belt_inspection,
  perform_belt_theft = perform_belt_theft
}
