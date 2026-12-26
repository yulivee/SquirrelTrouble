-- The focus of an excursion: the target that a squirrel saw from far away and roams towards.

local cooldowns = require("scripts.squirrels.cooldowns")
local intent_ops = require("scripts.squirrels.intent")
local position_ops = require("scripts.squirrels.position")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")

local target_is_on_cooldown = cooldowns.target_is_on_cooldown
local theft_is_available = cooldowns.theft_is_available
local local_target_intent = intent_ops.local_target_intent
local clone_position = position_ops.clone
local reached_position = position_ops.reached_position
local squirrel_state_for_region = state_ops.squirrel_state_for_region
local resolve_target_reference = target_ops.resolve_target_reference
local refresh_target_from_entity = targeting.refresh_target_from_entity

local function set_excursion_focus(record, target, intent)
  record.excursion_target = target and {
    target_type = target.target_type,
    item_name = target.item_name,
    count = target.count,
    position = target.position and clone_position(target.position) or nil,
    entity = target.entity,
    unit_number = target.unit_number,
    name = target.name
  } or nil
  record.excursion_intent = target and intent or nil
end

-- Returns the target and what the squirrel does there, or nil while it does not act on its focus:
-- it has not arrived yet, or it gives up and forgets the focus. The caller starts the approach.
local function target_on_arrival(record, entity, tick)
  local focus = record.excursion_target
  if record.mode ~= "roam" or not (focus and record.excursion_intent) then
    return nil, nil
  end

  local target_entity = resolve_target_reference(record.surface_index, focus)
  if not target_entity or target_is_on_cooldown(target_entity, tick) then
    set_excursion_focus(record, nil, nil)
    return nil, nil
  end

  if not reached_position(entity, target_entity.position, 1.4) then
    return nil, nil
  end

  local state, report = squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick)
  record.state = state

  local target = refresh_target_from_entity(target_entity, focus.target_type, focus.item_name)
  local intent = target and local_target_intent(state, report, focus.target_type, theft_is_available(record, tick))
  if not intent then
    set_excursion_focus(record, nil, nil)
    return nil, nil
  end

  return target, intent
end

return {
  set_excursion_focus = set_excursion_focus,
  target_on_arrival = target_on_arrival
}
