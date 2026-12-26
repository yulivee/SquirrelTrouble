-- A squirrel sits on a belt and rides along: it inspects the belt, or it steals from it.

local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local belt_ops = require("scripts.squirrels.belt")
local carrying_ops = require("scripts.squirrels.carrying")
local cooldowns = require("scripts.squirrels.cooldowns")
local excursion_ops = require("scripts.squirrels.excursion")
local feeder_visit = require("scripts.squirrels.feeder_visit")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local render_ops = require("scripts.squirrels.render")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")
local variant_ops = require("scripts.squirrels.variant")

local begin_belt_ride = belt_ops.begin_belt_ride
local clear_belt_ride = belt_ops.clear_belt_ride
local remove_belt_item = belt_ops.remove_belt_item
local carrying_remaining_capacity = carrying_ops.carrying_remaining_capacity
local set_carrying = carrying_ops.set_carrying
local note_target_cooldown = cooldowns.note_target_cooldown
local note_theft = cooldowns.note_theft
local theft_is_available = cooldowns.theft_is_available
local set_excursion_focus = excursion_ops.set_excursion_focus
local start_feeder_visit = feeder_visit.start_feeder_visit
local send_home = modes.send_home
local start_retreat = modes.start_retreat
local stop_entity = movement_ops.stop_entity
local sync_render = render_ops.sync_render
local region_report = state_ops.region_report
local resolve_target_reference = target_ops.resolve_target_reference
local serialize_target = target_ops.serialize_target
local find_nearby_belt_target = targeting.find_nearby_belt_target
local ensure_entity_variant = variant_ops.ensure_entity_variant

-- Reads record.intent, where nil means "steal", and the item and the line of record.target, so set
-- them first. Returns the current entity, because the squirrel now has its sitting variant.
local function start_belt_block(record, entity, belt_entity, tick)
  local intent = record.intent or "steal"
  local line_index = record.target and record.target.line_index or 1
  clear_belt_ride(record)
  record.mode = "blocking"
  record.intent = intent
  record.target = serialize_target(belt_entity, "belt", record.target and record.target.item_name or nil, 1)
  record.target.line_index = line_index
  set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.destination = nil
  record.arrival_distance = nil
  record.blocking_until_tick = tick + (
    intent == "inspect"
      and constants.squirrel_belt_inspect_duration
      or constants.squirrel_belt_block_duration
  )
  record.action_due_tick = intent == "inspect" and record.blocking_until_tick or tick
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  begin_belt_ride(record, entity, belt_entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel_sitting, belt_entity.direction) or entity
  stop_entity(entity)
  sync_render(record, entity)
  return entity
end

local function finish_belt_inspection(record, entity, tick)
  local belt_entity = resolve_target_reference(record.surface_index, record.target)
  if belt_entity and belt_entity.valid then
    note_target_cooldown(belt_entity, tick)
  end

  send_home(record, entity, tick)
end

-- One grab. Then the squirrel waits for the next grab, retreats, goes home, or visits a feeder.
-- Can replace the entity, so callers must read record.entity afterwards.
local function perform_belt_theft(record, entity, tick)
  local belt_entity = resolve_target_reference(record.surface_index, record.target)
  local item_name = record.target and record.target.item_name
  if not (belt_entity and belt_entity.valid and item_name) then
    if record.carrying then
      start_retreat(record, entity, tick)
    else
      send_home(record, entity, tick)
    end
    return false
  end

  local feeder = feeders.find_protecting_feeder(record.surface_index, belt_entity.position)
  if feeder then
    note_target_cooldown(belt_entity, tick)
    if record.carrying then
      start_retreat(record, entity, tick)
    else
      start_feeder_visit(record, entity, feeder, tick)
    end
    return false
  end

  -- Another squirrel of the region can have stolen since this one set out.
  if not record.carrying and not theft_is_available(record, tick) then
    send_home(record, entity, tick)
    return false
  end

  local remaining_capacity = carrying_remaining_capacity(record, item_name)
  if remaining_capacity <= 0 then
    note_target_cooldown(belt_entity, tick)
    start_retreat(record, entity, tick)
    return true
  end

  -- Cargo from a save of an older version has no quality and is normal.
  local cargo_quality = record.carrying and (record.carrying.quality or "normal") or nil
  local removed, quality = remove_belt_item(
    belt_entity,
    item_name,
    math.min(constants.squirrel_belt_grab_amount, remaining_capacity),
    cargo_quality
  )
  if removed <= 0 then
    local report = region_report(record.surface_index, record.region_x, record.region_y, tick)
    local replacement = find_nearby_belt_target(record, record.state, report, tick, entity.position, item_name, cargo_quality)
    if replacement then
      record.target = replacement
      record.mode = "blocking"
      record.intent = "steal"
      record.destination = nil
      record.arrival_distance = nil
      record.action_due_tick = tick + constants.squirrel_belt_grab_interval
      stop_entity(entity)
      return false
    end

    if record.carrying then
      note_target_cooldown(belt_entity, tick)
      start_retreat(record, entity, tick)
    else
      send_home(record, entity, tick)
    end
    return false
  end

  local started_empty_handed = not record.carrying
  set_carrying(record, entity, item_name, removed, quality)

  if started_empty_handed then
    note_theft(record, tick)
  end

  if carrying_remaining_capacity(record, item_name) <= 0 or tick >= (record.blocking_until_tick or tick) then
    note_target_cooldown(belt_entity, tick)
    start_retreat(record, entity, tick)
    return true
  end

  record.mode = "blocking"
  record.intent = "steal"
  record.destination = nil
  record.arrival_distance = nil
  record.action_due_tick = tick + constants.squirrel_belt_grab_interval
  stop_entity(entity)
  return true
end

return {
  start_belt_block = start_belt_block,
  finish_belt_inspection = finish_belt_inspection,
  perform_belt_theft = perform_belt_theft
}
