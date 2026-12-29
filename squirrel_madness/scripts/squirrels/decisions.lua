-- What a squirrel does next: when it is idle, when it arrives, and when its time for an action is over.
-- All functions need a valid entity. All can replace it, so callers must read record.entity afterwards.

local constants = require("scripts.constants")
local belt_theft = require("scripts.squirrels.belt_theft")
local carrying_ops = require("scripts.squirrels.carrying")
local chest_theft = require("scripts.squirrels.chest_theft")
local cooldowns = require("scripts.squirrels.cooldowns")
local excursion = require("scripts.squirrels.excursion")
local feeder_visit = require("scripts.squirrels.feeder_visit")
local flee = require("scripts.squirrels.flee")
local modes = require("scripts.squirrels.modes")
local position_ops = require("scripts.squirrels.position")
local stash_ops = require("scripts.squirrels.stash")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function process_idle_decision(record, entity, tick)
  if flee.flee_if_afraid(record, entity, tick) then
    return
  end

  local state, report = state_ops.squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick)
  record.state = state

  if record.carrying then
    modes.start_retreat(record, entity, tick)
    return
  end

  local local_target, local_intent = targeting.find_local_target(record, state, report, tick, entity.position)
  if local_target then
    modes.start_target_run(record, entity, local_target, local_intent, tick)
    return
  end

  -- Without an excursion target, the squirrel roams without a focus.
  local excursion_target, excursion_intent = targeting.find_excursion_target(record, state, report, tick, entity.position)
  modes.start_roam(record, entity, tick, report, excursion_target, excursion_intent)
end

-- Returns whether the squirrel has reached the target of its excursion and now approaches it.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
---@return boolean
local function approach_excursion_target(record, entity, tick)
  local target, intent = excursion.target_on_arrival(record, entity, tick)
  if not target then
    return false
  end

  modes.start_target_run(record, entity, target, intent, tick)
  return true
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
---@return boolean
local function is_due(record, entity, tick)
  return tick >= record.action_due_tick or modes.has_arrived(record, entity)
end

-- A thief can have loot from the belt before.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function give_up_target(record, entity, tick)
  if record.carrying then
    modes.start_retreat(record, entity, tick)
  else
    modes.send_home(record, entity, tick)
  end
end

-- Also runs when the time for the walk is over. A squirrel that is still away from its target then gives up,
-- and squirrels leave the target alone for a while, because there may be no way to it.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function arrive_at_target(record, entity, tick)
  local target_entity = target_ops.resolve_target_reference(record.surface_index, record.target)
  local target_type = target_entity and record.target.target_type

  if target_entity and not modes.has_arrived(record, entity) then
    cooldowns.note_target_cooldown(target_entity, tick)
    give_up_target(record, entity, tick)
    return
  end

  if target_type == "belt" then
    ---@cast target_entity -?
    belt_theft.start_belt_block(record, entity, target_entity, tick)
  elseif target_type == "feeder" then
    ---@cast target_entity -?
    feeder_visit.start_feeder_visit(record, entity, target_entity, tick)
  elseif target_type == "chest" and record.intent == "steal" then
    chest_theft.perform_chest_theft(record, entity, tick)
  elseif target_type == "chest" then
    modes.start_inspection(record, entity, tick)
  else
    give_up_target(record, entity, tick)
  end
end

-- The next step of a squirrel that sits on a belt or eats at a feeder. No intent means theft.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function continue_blocking(record, entity, tick)
  if record.intent == "inspect" then
    belt_theft.finish_belt_inspection(record, entity, tick)
  elseif record.intent == "feed" then
    feeder_visit.perform_feeder_visit(record, entity, tick)
  else
    belt_theft.perform_belt_theft(record, entity, tick)
  end
end

-- Loot must not jump into a stash that is far away. The stash can be another one than at the start of
-- the retreat, because that one can be full or gone.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function finish_retreat(record, entity, tick)
  local stash = record.carrying and stash_ops.ensure_stash(record, record.carrying, entity.position)
  local is_far = stash and not position_ops.reached_position(entity, stash.position, constants.squirrel_stash_reach)

  if is_far and tick < record.action_due_tick then
    modes.start_retreat(record, entity, tick)
  elseif is_far then
    -- The squirrel cannot get there, so it drops the loot instead of trying forever.
    carrying_ops.spill(record, entity.surface, entity.position)
    modes.send_home(record, entity, tick)
  elseif carrying_ops.deposit(record, entity) then
    modes.send_home(record, entity, tick)
  else
    modes.enter_idle(record, entity, tick)
  end
end

-- What a squirrel does in each mode when it arrives or when its time is over. The modes "idle" and
-- "flee" are missing, because the update functions handle them.
local ARRIVALS = {
  roam = modes.enter_idle,
  approach = arrive_at_target,
  inspect = modes.enter_idle,
  blocking = continue_blocking,
  retreat = finish_retreat
}

-- Call it in every tick. It does nothing unless the squirrel flees.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function update_fleeing_squirrel(record, entity, tick)
  if record.mode ~= "flee" then
    return
  end

  local fear_position = flee.current_fear_position(record, tick)
  if not fear_position then
    process_idle_decision(record, entity, tick)
  elseif flee.makes_no_progress(record, entity, tick) or is_due(record, entity, tick) then
    flee.start_flee(record, entity, tick, fear_position)
  end
end

-- Call it every squirrel_update_interval ticks, after update_fleeing_squirrel.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function update_squirrel(record, entity, tick)
  if record.mode == "idle" then
    if tick >= record.next_decision_tick then
      process_idle_decision(record, entity, tick)
    end
    return
  end

  if record.mode == "roam" and approach_excursion_target(record, entity, tick) then
    return
  end

  local arrive = ARRIVALS[record.mode]
  if arrive and is_due(record, entity, tick) then
    arrive(record, entity, tick)
  end
end

return {
  process_idle_decision = process_idle_decision,
  update_fleeing_squirrel = update_fleeing_squirrel,
  update_squirrel = update_squirrel
}
