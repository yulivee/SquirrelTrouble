local cooldowns = require("scripts.squirrels.cooldowns")
local intent_ops = require("scripts.squirrels.intent")
local position_ops = require("scripts.squirrels.position")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")

local target_is_on_cooldown = cooldowns.target_is_on_cooldown
local theft_is_available = cooldowns.theft_is_available
local local_target_intent = intent_ops.local_target_intent
local clone_position = position_ops.clone
local reached_position = position_ops.reached_position
local squirrel_state_for_region = state_ops.squirrel_state_for_region
local resolve_target_reference = target_ops.resolve_target_reference

local M = {}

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

function M.install(deps)
  local start_target_run = deps.start_target_run
  local refresh_target_from_entity = deps.refresh_target_from_entity

  local function maybe_commit_roam_target(record, entity, tick)
    if record.mode ~= "roam" or not (record.excursion_target and record.excursion_intent) then
      return false
    end

    local focus = record.excursion_target
    local target_entity = resolve_target_reference(record.surface_index, focus)
    if not (target_entity and target_entity.valid) then
      set_excursion_focus(record, nil, nil)
      return false
    end

    if target_is_on_cooldown(target_entity, tick) then
      set_excursion_focus(record, nil, nil)
      return false
    end

    if not reached_position(entity, target_entity.position, 1.4) then
      return false
    end

    local state, report = squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick)
    record.state = state

    local refreshed_target = refresh_target_from_entity(target_entity, focus.target_type, focus.item_name)
    if not refreshed_target then
      set_excursion_focus(record, nil, nil)
      return false
    end

    local intent = local_target_intent(state, report, focus.target_type, theft_is_available(record, tick))
    if not intent then
      set_excursion_focus(record, nil, nil)
      return false
    end

    start_target_run(record, entity, refreshed_target, intent, tick)
    return true
  end

  return {
    maybe_commit_roam_target = maybe_commit_roam_target
  }
end

M.set_excursion_focus = set_excursion_focus

return M
