-- What a squirrel does next: idle, go home, retreat, roam, or approach a target. The caller has already
-- decided. Each of these functions ends what the squirrel did before. All can replace the entity, so
-- callers must read record.entity afterwards.
-- stop_activity is for the files that start an activity at a target.

local constants = require("scripts.constants")
local math2d = require("math2d")
local belt_ops = require("scripts.squirrels.belt")
local excursion = require("scripts.squirrels.excursion")
local intent_ops = require("scripts.squirrels.intent")
local movement_ops = require("scripts.squirrels.movement")
local position_ops = require("scripts.squirrels.position")
local render_ops = require("scripts.squirrels.render")
local roam_ops = require("scripts.squirrels.roam")
local stash_ops = require("scripts.squirrels.stash")
local target_ops = require("scripts.squirrels.target")
local variant_ops = require("scripts.squirrels.variant")

local clear_belt_ride = belt_ops.clear_belt_ride
local set_excursion_focus = excursion.set_excursion_focus
local state_wander_distance = intent_ops.state_wander_distance
local move_entity = movement_ops.move_entity
local stop_entity = movement_ops.stop_entity
local clone_position = position_ops.clone
local sync_render = render_ops.sync_render
local bounded_roam_destination = roam_ops.bounded_roam_destination
local idle_pause_duration = roam_ops.idle_pause_duration
local ensure_stash = stash_ops.ensure_stash
local set_record_stash = stash_ops.set_record_stash
local serialize_target = target_ops.serialize_target
local ensure_entity_variant = variant_ops.ensure_entity_variant

local function stop_activity(record)
  clear_belt_ride(record)
  set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
end

local function walk_to(record, entity, destination, arrival_distance, tick)
  record.destination = clone_position(destination)
  record.arrival_distance = arrival_distance
  record.action_due_tick = tick + constants.squirrel_move_timeout
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  move_entity(entity, destination)
end

local function enter_idle(record, entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  stop_activity(record)
  record.mode = "idle"
  record.intent = nil
  record.target = nil
  record.destination = nil
  record.arrival_distance = nil
  record.action_due_tick = tick + idle_pause_duration(record)
  record.next_decision_tick = record.action_due_tick
  stop_entity(entity)
  sync_render(record, entity)
end

local function send_home(record, entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  stop_activity(record)
  set_record_stash(record, nil)
  record.mode = "roam"
  record.intent = nil
  record.target = nil
  walk_to(record, entity, record.home_position, 0.8, tick)
  sync_render(record, entity)
end

-- The time for the retreat grows with the distance, because the loot is dropped when the time is over.
local function start_retreat(record, entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  local stash = ensure_stash(record, record.carrying, record.home_position)
  stop_activity(record)
  record.mode = "retreat"
  record.intent = "deposit"
  record.target = stash and serialize_target(stash, "stash") or nil
  record.blocking_until_tick = nil
  walk_to(record, entity, stash and stash.position or record.home_position, constants.squirrel_stash_reach, tick)
  local distance = math2d.position.distance(entity.position, record.destination)
  record.action_due_tick = record.action_due_tick + math.ceil(distance / entity.speed)
  sync_render(record, entity)
end

-- Reads record.state, so set it first. With a focus, the squirrel roams towards it.
---@param report RegionReport?
local function start_roam(record, entity, tick, report, focus, focus_intent)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  stop_activity(record)
  record.roam_step = (record.roam_step or 0) + 1
  local destination = bounded_roam_destination(
    record,
    entity,
    state_wander_distance(record.state, report),
    focus and focus.position,
    record.state
  )

  local surface = game.surfaces[record.surface_index]
  if surface then
    destination = surface.find_non_colliding_position(constants.names.squirrel, destination, 4, 0.5, true) or destination
  end

  record.mode = "roam"
  record.intent = nil
  record.target = nil
  set_excursion_focus(record, focus, focus_intent)
  record.blocking_until_tick = nil
  walk_to(record, entity, destination, 0.8, tick)
end

local function start_target_run(record, entity, target, intent, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  stop_activity(record)
  record.mode = "approach"
  record.intent = intent
  record.target = target
  record.blocking_until_tick = nil
  walk_to(record, entity, target.position, target.target_type == "belt" and 0.18 or 0.45, tick)
end

return {
  enter_idle = enter_idle,
  send_home = send_home,
  start_retreat = start_retreat,
  start_roam = start_roam,
  start_target_run = start_target_run,
  stop_activity = stop_activity
}
