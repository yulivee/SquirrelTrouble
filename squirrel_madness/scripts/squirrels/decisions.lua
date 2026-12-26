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
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")

local finish_belt_inspection = belt_theft.finish_belt_inspection
local perform_belt_theft = belt_theft.perform_belt_theft
local start_belt_block = belt_theft.start_belt_block
local deposit = carrying_ops.deposit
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
local squirrel_state_for_region = state_ops.squirrel_state_for_region
local resolve_target_reference = target_ops.resolve_target_reference
local find_excursion_target = targeting.find_excursion_target
local find_local_target = targeting.find_local_target

local function resolve_target(record)
  return resolve_target_reference(record.surface_index, record.target)
end

local function process_idle_decision(record, entity, tick)
  local fear_position = current_fear_position(record, tick)
  if fear_position then
    start_flee(record, entity, tick, fear_position)
    return
  end

  local state, report = squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick)
  record.state = state
  local origin_position = (entity and entity.valid and entity.position) or record.home_position

  if record.carrying then
    start_retreat(record, entity, tick)
    return
  end

  local local_target, local_intent = find_local_target(record, state, report, tick, origin_position)
  if local_target and local_intent then
    start_target_run(record, entity, local_target, local_intent, tick)
    return
  end

  local excursion_target, excursion_intent = find_excursion_target(record, state, report, tick, origin_position)
  if excursion_target then
    start_roam(record, entity, tick, report, excursion_target, excursion_intent)
    return
  end

  start_roam(record, entity, tick, report)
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

local function process_arrival(record, entity, tick)
  local target_entity = resolve_target(record)

  if record.mode == "roam" then
    if approach_excursion_target(record, entity, tick) then
      return
    end
    enter_idle(record, entity, tick)
    return
  end

  if record.mode == "approach" then
    if not target_entity then
      send_home(record, entity, tick)
      return
    end

    if record.target.target_type == "belt" then
      start_belt_block(record, entity, target_entity, tick)
      return
    end

    if record.target.target_type == "feeder" then
      start_feeder_visit(record, entity, target_entity, tick)
      return
    end

    if record.target.target_type == "chest" then
      if record.intent == "steal" then
        perform_chest_theft(record, entity, tick)
      else
        record.mode = "inspect"
        record.destination = nil
        record.arrival_distance = nil
        record.action_due_tick = tick + constants.squirrel_curious_pause_duration
        stop_entity(entity)
      end
      return
    end

    send_home(record, entity, tick)
    return
  end

  if record.mode == "inspect" then
    enter_idle(record, entity, tick)
    return
  end

  if record.mode == "blocking" then
    if record.intent == "inspect" then
      finish_belt_inspection(record, entity, tick)
    elseif record.intent == "feed" then
      perform_feeder_visit(record, entity, tick)
    else
      perform_belt_theft(record, entity, tick)
    end
    return
  end

  if record.mode == "retreat" then
    if deposit(record, entity) then
      send_home(record, entity, tick)
    else
      enter_idle(record, entity, tick)
    end
  end
end

-- Call it in every tick. It does nothing unless the squirrel flees.
local function update_fleeing_squirrel(record, entity, tick)
  if record.mode ~= "flee" then
    return
  end

  local fear_position = current_fear_position(record, tick)

  if not fear_position then
    process_idle_decision(record, entity, tick)
  elseif
    flee_is_stuck(record, entity, tick)
    or
    (record.destination and reached_position(entity, record.destination, record.arrival_distance))
    or tick >= record.action_due_tick
  then
    start_flee(record, entity, tick, fear_position)
  end
end

-- Call it every squirrel_update_interval ticks, after update_fleeing_squirrel.
local function update_squirrel(record, entity, tick)
  if record.mode == "idle" and tick >= record.next_decision_tick then
    process_idle_decision(record, entity, tick)
  elseif record.mode == "roam" and approach_excursion_target(record, entity, tick) then -- luacheck: ignore 542
    -- Roaming excursions commit to real targets once the squirrel reaches them.
  elseif
    record.mode == "roam"
    and record.destination
    and reached_position(entity, record.destination, record.arrival_distance)
  then
    process_arrival(record, entity, tick)
  elseif record.mode == "roam" and tick >= record.action_due_tick then
    enter_idle(record, entity, tick)
  elseif tick >= record.action_due_tick then
    process_arrival(record, entity, tick)
  elseif
    record.mode ~= "roam"
    and record.destination
    and reached_position(entity, record.destination, record.arrival_distance)
  then
    process_arrival(record, entity, tick)
  end
end

return {
  process_idle_decision = process_idle_decision,
  update_fleeing_squirrel = update_fleeing_squirrel,
  update_squirrel = update_squirrel
}
