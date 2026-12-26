-- What a squirrel does next: when it is idle, when it arrives, and when its time for an action is over.
-- All functions need a valid entity. All can replace it, so callers must read record.entity afterwards.

local constants = require("scripts.constants")
local belt_theft = require("scripts.squirrels.belt_theft")
local carrying_ops = require("scripts.squirrels.carrying")
local chest_theft = require("scripts.squirrels.chest_theft")
local excursion = require("scripts.squirrels.excursion")
local feeder_visit = require("scripts.squirrels.feeder_visit")
local flee = require("scripts.squirrels.flee")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local position_ops = require("scripts.squirrels.position")
local stash_ops = require("scripts.squirrels.stash")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")

local finish_belt_inspection = belt_theft.finish_belt_inspection
local perform_belt_theft = belt_theft.perform_belt_theft
local start_belt_block = belt_theft.start_belt_block
local deposit = carrying_ops.deposit
local spill = carrying_ops.spill
local perform_chest_theft = chest_theft.perform_chest_theft
local perform_feeder_visit = feeder_visit.perform_feeder_visit
local start_feeder_visit = feeder_visit.start_feeder_visit
local current_fear_position = flee.current_fear_position
local flee_is_stuck = flee.flee_is_stuck
local start_flee = flee.start_flee
local enter_idle = modes.enter_idle
local send_home = modes.send_home
local start_retreat = modes.start_retreat
local start_roam = modes.start_roam
local start_target_run = modes.start_target_run
local stop_entity = movement_ops.stop_entity
local reached_position = position_ops.reached_position
local ensure_stash = stash_ops.ensure_stash
local squirrel_state_for_region = state_ops.squirrel_state_for_region
local resolve_target_reference = target_ops.resolve_target_reference
local find_excursion_target = targeting.find_excursion_target
local find_local_target = targeting.find_local_target

local function process_idle_decision(record, entity, tick)
  local fear_position = current_fear_position(record, tick)
  if fear_position then
    start_flee(record, entity, tick, fear_position)
    return
  end

  local state, report = squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick)
  record.state = state

  if record.carrying then
    start_retreat(record, entity, tick)
    return
  end

  local local_target, local_intent = find_local_target(record, state, report, tick, entity.position)
  if local_target then
    start_target_run(record, entity, local_target, local_intent, tick)
    return
  end

  -- Without an excursion target, the squirrel roams without a focus.
  local excursion_target, excursion_intent = find_excursion_target(record, state, report, tick, entity.position)
  start_roam(record, entity, tick, report, excursion_target, excursion_intent)
end

-- Returns whether the squirrel has reached the target of its excursion and now approaches it.
local function approach_excursion_target(record, entity, tick)
  local target, intent = excursion.target_on_arrival(record, entity, tick)
  if not target then
    return false
  end

  start_target_run(record, entity, target, intent, tick)
  return true
end

local function is_due(record, entity, tick)
  return tick >= record.action_due_tick
    or (record.destination and reached_position(entity, record.destination, record.arrival_distance))
end

local function inspect_chest(record, entity, tick)
  record.mode = "inspect"
  record.destination = nil
  record.arrival_distance = nil
  record.action_due_tick = tick + constants.squirrel_curious_pause_duration
  stop_entity(entity)
end

-- Also runs when the time for the walk is over, so the squirrel can still be away from its target.
local function arrive_at_target(record, entity, tick)
  local target_entity = resolve_target_reference(record.surface_index, record.target)
  local target_type = target_entity and record.target.target_type

  if target_type == "belt" then
    start_belt_block(record, entity, target_entity, tick)
  elseif target_type == "feeder" then
    start_feeder_visit(record, entity, target_entity, tick)
  elseif target_type == "chest" and record.intent == "steal" then
    perform_chest_theft(record, entity, tick)
  elseif target_type == "chest" then
    inspect_chest(record, entity, tick)
  else
    send_home(record, entity, tick)
  end
end

-- The next step of a squirrel that sits on a belt or eats at a feeder. No intent means theft.
local function continue_blocking(record, entity, tick)
  if record.intent == "inspect" then
    finish_belt_inspection(record, entity, tick)
  elseif record.intent == "feed" then
    perform_feeder_visit(record, entity, tick)
  else
    perform_belt_theft(record, entity, tick)
  end
end

-- Loot must not jump into a stash that is far away. The stash can be another one than at the start of
-- the retreat, because that one can be full or gone.
local function finish_retreat(record, entity, tick)
  local stash = record.carrying and ensure_stash(record, record.carrying, entity.position)
  local is_far = stash and not reached_position(entity, stash.position, constants.squirrel_stash_reach)

  if is_far and tick < record.action_due_tick then
    start_retreat(record, entity, tick)
  elseif is_far then
    -- The squirrel cannot get there, so it drops the loot instead of trying forever.
    spill(record, entity.surface, entity.position)
    send_home(record, entity, tick)
  elseif deposit(record, entity) then
    send_home(record, entity, tick)
  else
    enter_idle(record, entity, tick)
  end
end

-- What a squirrel does in each mode when it arrives or when its time is over. The modes "idle" and
-- "flee" are missing, because the update functions handle them.
local ARRIVALS = {
  roam = enter_idle,
  approach = arrive_at_target,
  inspect = enter_idle,
  blocking = continue_blocking,
  retreat = finish_retreat
}

-- Call it in every tick. It does nothing unless the squirrel flees.
local function update_fleeing_squirrel(record, entity, tick)
  if record.mode ~= "flee" then
    return
  end

  local fear_position = current_fear_position(record, tick)
  if not fear_position then
    process_idle_decision(record, entity, tick)
  elseif flee_is_stuck(record, entity, tick) or is_due(record, entity, tick) then
    start_flee(record, entity, tick, fear_position)
  end
end

-- Call it every squirrel_update_interval ticks, after update_fleeing_squirrel.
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
