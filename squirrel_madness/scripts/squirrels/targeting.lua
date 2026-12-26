local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local math2d = require("math2d")
local cooldowns = require("scripts.squirrels.cooldowns")
local intent_ops = require("scripts.squirrels.intent")
local item_choice = require("scripts.squirrels.item_choice")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")

local serialize_target = target_ops.serialize_target
local resolve_target_reference = target_ops.resolve_target_reference
local squirrel_state_for_region = state_ops.squirrel_state_for_region
local target_is_on_cooldown = cooldowns.target_is_on_cooldown
local theft_is_available = cooldowns.theft_is_available
local choose_belt_item = item_choice.choose_belt_item
local choose_chest_item = item_choice.choose_chest_item
local choose_feeder_item = item_choice.choose_feeder_item
local state_wander_distance = intent_ops.state_wander_distance
local state_local_target_radius = intent_ops.state_local_target_radius
local state_can_steal = intent_ops.state_can_steal
local local_target_intent = intent_ops.local_target_intent

local M = {}

function M.install(deps)
  local start_target_run = deps.start_target_run
  local reached_position = deps.reached_position
  local set_excursion_focus = deps.set_excursion_focus

  local function target_area(origin, radius)
    return {
      left_top = {x = origin.x - radius, y = origin.y - radius},
      right_bottom = {x = origin.x + radius, y = origin.y + radius}
    }
  end

  local function build_squirrel_target(record, opportunity, origin_position, tick, max_distance_from_origin, max_distance_from_home)
    local entity = resolve_target_reference(record.surface_index, opportunity)
    if not (entity and entity.valid) or target_is_on_cooldown(entity, tick) then
      return nil
    end

    local current_distance_squared = math2d.position.distance_squared(origin_position, entity.position)
    if max_distance_from_origin and current_distance_squared > (max_distance_from_origin * max_distance_from_origin) then
      return nil
    end

    local target_radius = opportunity.target_type == "belt"
      and constants.squirrel_belt_target_radius
      or constants.squirrel_chest_target_radius
    if max_distance_from_home then
      target_radius = math.min(target_radius, max_distance_from_home)
    end

    if math2d.position.distance_squared(record.home_position, entity.position) > (target_radius * target_radius) then
      return nil
    end

    local candidate = serialize_target(entity, opportunity.target_type, opportunity.item_name, opportunity.count)
    if not candidate then
      return nil
    end

    candidate.score = opportunity.base_score or 0
    if candidate.item_name and record.last_loot_name and record.last_loot_name == candidate.item_name then
      candidate.score = candidate.score + constants.squirrel_repeat_item_bonus
    end

    candidate.score = candidate.score - (current_distance_squared * 0.015)
    if candidate.target_type == "belt" then
      candidate.score = candidate.score + 6
    elseif candidate.target_type == "feeder" then
      candidate.score = candidate.score + 10
    end

    return candidate
  end

  local function belt_is_protected(surface_index, position)
    return feeders.find_protecting_feeder(surface_index, position) ~= nil
  end

  local function consider_scanned_target(record, entity, target_type, state, report, tick, origin_position, can_theft, max_distance_from_origin, max_distance_from_home, preferred_item_name, item_name_filter, inspect_bonus, best, best_intent)
    if not (entity and entity.valid) then
      return best, best_intent
    end

    if target_type == "belt" and belt_is_protected(record.surface_index, entity.position) then
      return best, best_intent
    end

    if target_is_on_cooldown(entity, tick) then
      return best, best_intent
    end

    local intent = local_target_intent(state, report, target_type, can_theft)
    if not intent then
      return best, best_intent
    end

    local opportunity
    if target_type == "belt" then
      opportunity = choose_belt_item(entity, preferred_item_name, intent == "inspect")
    elseif target_type == "chest" then
      opportunity = choose_chest_item(entity, preferred_item_name)
    elseif target_type == "feeder" then
      opportunity = choose_feeder_item(entity, report)
    end
    if not opportunity then
      return best, best_intent
    end

    if item_name_filter and opportunity.item_name ~= item_name_filter then
      return best, best_intent
    end

    local candidate = build_squirrel_target(record, opportunity, origin_position, tick, max_distance_from_origin, max_distance_from_home)
    if not candidate then
      return best, best_intent
    end

    if intent == "inspect" then
      candidate.score = candidate.score + (inspect_bonus or 0)
    end

    if not best or candidate.score > best.score then
      return candidate, intent
    end

    return best, best_intent
  end

  local function scan_targets_near_position(record, state, report, tick, origin_position, search_radius, max_distance_from_origin, max_distance_from_home, options)
    local surface = game.surfaces[record.surface_index]
    if not surface or not search_radius or search_radius <= 0 then
      return nil, nil
    end

    local can_theft = state_can_steal(state) and theft_is_available(record, tick)
    local area = target_area(origin_position, search_radius)
    local best
    local best_intent
    local preferred_item_name = options and options.preferred_item_name or record.last_loot_name
    local item_name_filter = options and options.item_name_filter or nil
    local inspect_bonus = options and options.inspect_bonus or 0

    for _, entity in ipairs(surface.find_entities_filtered({area = area, type = {"transport-belt", "underground-belt", "splitter"}})) do
      best, best_intent = consider_scanned_target(record, entity, "belt", state, report, tick, origin_position, can_theft, max_distance_from_origin, max_distance_from_home, preferred_item_name, item_name_filter, inspect_bonus, best, best_intent)
    end

    for _, entity in ipairs(surface.find_entities_filtered({area = area, name = constants.feeder_entity_names})) do
      best, best_intent = consider_scanned_target(record, entity, "feeder", state, report, tick, origin_position, can_theft, max_distance_from_origin, max_distance_from_home, preferred_item_name, nil, inspect_bonus, best, best_intent)
    end

    if options and options.include_chests == false then
      return best, best_intent
    end

    for _, entity in ipairs(surface.find_entities_filtered({area = area, type = {"container", "logistic-container"}})) do
      if not constants.feeder_variant_by_name[entity.name] then
        best, best_intent = consider_scanned_target(record, entity, "chest", state, report, tick, origin_position, can_theft, max_distance_from_origin, max_distance_from_home, preferred_item_name, item_name_filter, inspect_bonus, best, best_intent)
      end
    end

    return best, best_intent
  end

  local function find_local_target(record, state, report, tick, origin_position)
    local radius = state_local_target_radius(state)
    if not radius then
      return nil, nil
    end

    local home_limit = state_wander_distance(state, report) + radius
    return scan_targets_near_position(record, state, report, tick, origin_position, radius, radius, home_limit, {inspect_bonus = 4})
  end

  local function find_excursion_target(record, state, report, tick, origin_position)
    local home_limit = state_wander_distance(state, report) + state_local_target_radius(state)
    return scan_targets_near_position(record, state, report, tick, origin_position, home_limit, nil, home_limit)
  end

  local function find_nearby_belt_target(record, state, report, tick, origin_position, item_name, quality)
    local surface = game.surfaces[record.surface_index]
    if not surface then
      return nil
    end

    local home_limit = state_wander_distance(state, report) + constants.squirrel_belt_handoff_radius
    local best

    for _, entity in ipairs(surface.find_entities_filtered({area = target_area(origin_position, constants.squirrel_belt_handoff_radius), type = {"transport-belt", "underground-belt", "splitter"}})) do
      if entity.valid
        and not target_is_on_cooldown(entity, tick)
        and not belt_is_protected(record.surface_index, entity.position)
      then
        local opportunity = choose_belt_item(entity, item_name, false, quality)
        if opportunity and opportunity.item_name == item_name then
          local candidate = build_squirrel_target(record, opportunity, origin_position, tick, constants.squirrel_belt_handoff_radius, home_limit)
          if candidate and (not best or candidate.score > best.score) then
            best = candidate
          end
        end
      end
    end

    return best
  end

  local function refresh_target_from_entity(target_entity, target_type, preferred_item_name, report)
    if target_type == "belt" and belt_is_protected(target_entity.surface.index, target_entity.position) then
      return nil
    end

    local opportunity
    if target_type == "belt" then
      opportunity = choose_belt_item(target_entity, preferred_item_name)
    elseif target_type == "chest" then
      opportunity = choose_chest_item(target_entity, preferred_item_name)
    elseif target_type == "feeder" then
      opportunity = choose_feeder_item(target_entity, report)
    end

    if not opportunity then
      return nil
    end

    return serialize_target(target_entity, target_type, opportunity.item_name, opportunity.count)
  end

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

    local refreshed_target = refresh_target_from_entity(target_entity, focus.target_type, focus.item_name, report)
    if not refreshed_target then
      set_excursion_focus(record, nil, nil)
      return false
    end

    local can_theft = state_can_steal(state) and theft_is_available(record, tick)
    local intent = local_target_intent(state, report, focus.target_type, can_theft)
    if not intent then
      set_excursion_focus(record, nil, nil)
      return false
    end

    start_target_run(record, entity, refreshed_target, intent, tick)
    return true
  end

  return {
    find_local_target = find_local_target,
    find_excursion_target = find_excursion_target,
    find_nearby_belt_target = find_nearby_belt_target,
    maybe_commit_roam_target = maybe_commit_roam_target
  }
end

return M
