local constants = require("scripts.constants")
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

local function enter_idle(record, entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  clear_belt_ride(record)
  record.mode = "idle"
  record.intent = nil
  record.target = nil
  set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.destination = nil
  record.arrival_distance = nil
  record.action_due_tick = tick + idle_pause_duration(record)
  record.next_decision_tick = record.action_due_tick
  stop_entity(entity)
  sync_render(record, entity)
end

local function send_home(record, entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  clear_belt_ride(record)
  record.mode = "roam"
  record.target = nil
  record.intent = nil
  set_excursion_focus(record, nil, nil)
  set_record_stash(record, nil)
  record.feeder_nibbles_remaining = nil
  record.destination = clone_position(record.home_position)
  record.arrival_distance = 0.8
  record.action_due_tick = tick + constants.squirrel_move_timeout
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  move_entity(entity, record.home_position)
  sync_render(record, entity)
end

local function start_retreat(record, entity, tick)
  local stash = ensure_stash(record, record.carrying, record.home_position)
  clear_belt_ride(record)
  record.mode = "retreat"
  record.intent = "deposit"
  set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.target = stash and serialize_target(stash, "stash") or nil
  record.destination = stash and clone_position(stash.position) or clone_position(record.home_position)
  record.arrival_distance = 0.8
  record.blocking_until_tick = nil
  record.action_due_tick = tick + constants.squirrel_move_timeout
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  move_entity(entity, record.destination)
  sync_render(record, entity)
end

local function start_roam(record, entity, tick, state, report, preferred_target, preferred_intent)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  clear_belt_ride(record)
  record.roam_step = (record.roam_step or 0) + 1
  local destination = bounded_roam_destination(
    record,
    entity,
    state_wander_distance(state or record.state or "calm", report),
    preferred_target and preferred_target.position or nil,
    state or record.state
  )

  local surface = game.surfaces[record.surface_index]
  if surface then
    destination = surface.find_non_colliding_position(constants.names.squirrel, destination, 4, 0.5, true) or destination
  end

  record.mode = "roam"
  record.intent = nil
  record.target = nil
  set_excursion_focus(record, preferred_target, preferred_intent)
  record.feeder_nibbles_remaining = nil
  record.destination = clone_position(destination)
  record.arrival_distance = 0.8
  record.blocking_until_tick = nil
  record.action_due_tick = tick + constants.squirrel_move_timeout
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  move_entity(entity, destination)
end

local function start_target_run(record, entity, target, intent, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  clear_belt_ride(record)
  record.mode = "approach"
  record.intent = intent
  record.target = target
  set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.destination = clone_position(target.position)
  record.arrival_distance = target.target_type == "belt" and 0.18 or 0.45
  record.blocking_until_tick = nil
  record.action_due_tick = tick + constants.squirrel_move_timeout
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  move_entity(entity, target.position)
end

return {
  enter_idle = enter_idle,
  send_home = send_home,
  start_retreat = start_retreat,
  start_roam = start_roam,
  start_target_run = start_target_run
}
