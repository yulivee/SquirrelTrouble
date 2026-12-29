local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local math2d = require("math2d")
local cooldowns = require("scripts.squirrels.cooldowns")
local intent_ops = require("scripts.squirrels.intent")
local item_choice = require("scripts.squirrels.item_choice")
local target_ops = require("scripts.squirrels.target")
local position_util = require("scripts.util.position")

---@class TargetSearch
---@field record SquirrelRecord
---@field state SquirrelState
---@field report RegionReport?
---@field tick integer
---@field origin_position MapPosition
---@field radius number
---@field max_distance_from_origin number?
---@field max_distance_from_home number
---@field inspect_bonus number added to the score of a target that the squirrel only inspects

-- Squirrels come back to a target only after a while, and a stocked feeder keeps them off a belt.
---@param entity LuaEntity
---@param target_type SquirrelTargetType
---@param tick integer
---@return boolean?
local function is_left_alone(entity, target_type, tick)
  return cooldowns.target_is_on_cooldown(entity, tick)
    or target_type == "belt" and feeders.find_protecting_feeder(entity.surface.index, entity.position) ~= nil
end

-- What the squirrel does at the entity if it acts now, or nil when it leaves the entity alone. It does not
-- look at the items there.
---@param record SquirrelRecord
---@param state SquirrelState
---@param report RegionReport?
---@param entity LuaEntity
---@param target_type SquirrelTargetType
---@param tick integer
---@return SquirrelIntent?
local function intent_at(record, state, report, entity, target_type, tick)
  if is_left_alone(entity, target_type, tick) then
    return nil
  end

  return intent_ops.local_target_intent(state, report, target_type, cooldowns.theft_is_available(record, tick))
end

-- The caller checks first that squirrels do not leave the target alone.
---@param record SquirrelRecord
---@param opportunity SquirrelTarget
---@param origin_position MapPosition
---@param max_distance_from_origin number?
---@param max_distance_from_home number
---@return SquirrelTarget?
local function build_squirrel_target(record, opportunity, origin_position, max_distance_from_origin, max_distance_from_home)
  local entity = opportunity.entity
  local current_distance_squared = math2d.position.distance_squared(origin_position, entity.position)
  if max_distance_from_origin and current_distance_squared > (max_distance_from_origin * max_distance_from_origin) then
    return nil
  end

  ---@type number
  local target_radius = opportunity.target_type == "belt"
    and constants.squirrel_belt_target_radius
    or constants.squirrel_chest_target_radius
  target_radius = math.min(target_radius, max_distance_from_home)

  if math2d.position.distance_squared(record.home_position, entity.position) > (target_radius * target_radius) then
    return nil
  end

  local candidate = target_ops.serialize_target(entity, opportunity.target_type, opportunity.item_name, opportunity.count)
  candidate.line_index = opportunity.line_index
  candidate.score = 0
  if candidate.item_name and record.last_loot_name == candidate.item_name then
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

-- How much a squirrel likes what it finds at a target. The bonus for the item that it stole last is not
-- part of it, because build_squirrel_target adds that bonus.
---@param target_type SquirrelTargetType
---@param item_name string? nil for an empty belt
---@param report RegionReport?
---@return number
local function target_desirability(target_type, item_name, report)
  if not item_name then
    return 4
  end

  local desirability = item_choice.item_desirability(item_name)
  if target_type == "feeder" then
    local habitat_pressure = report and report.habitat_pressure or 0
    desirability = desirability + 18 + math.min(habitat_pressure / 8, 10)
  end

  return desirability
end

-- Returns the entity as a target and what the squirrel wants to do there, or nil.
---@param search TargetSearch
---@param entity LuaEntity
---@param target_type SquirrelTargetType
---@return SquirrelTarget?
---@return SquirrelIntent?
local function consider_scanned_target(search, entity, target_type)
  local record = search.record

  local intent = intent_at(record, search.state, search.report, entity, target_type, search.tick)
  if not intent then
    return nil, nil
  end

  local opportunity = item_choice.choose_item(entity, target_type, record.last_loot_name, intent == "inspect")
  if not opportunity then
    return nil, nil
  end

  local candidate = build_squirrel_target(record, opportunity, search.origin_position, search.max_distance_from_origin, search.max_distance_from_home)
  if not candidate then
    return nil, nil
  end

  candidate.score = candidate.score + target_desirability(target_type, candidate.item_name, search.report)
  if intent == "inspect" then
    candidate.score = candidate.score + search.inspect_bonus
  end

  return candidate, intent
end

---@param search TargetSearch
---@return SquirrelTarget?
---@return SquirrelIntent?
local function scan_targets(search)
  local surface = game.surfaces[search.record.surface_index]
  if not surface then
    return nil, nil
  end

  local area = position_util.square_around(search.origin_position, search.radius)
  local best
  local best_intent

  ---@param entities LuaEntity[]
  ---@param target_type SquirrelTargetType
  local function consider_all(entities, target_type)
    for _, entity in ipairs(entities) do
      local candidate, intent = consider_scanned_target(search, entity, target_type)
      if candidate and (not best or candidate.score > best.score) then
        best, best_intent = candidate, intent
      end
    end
  end

  -- A dark tunnel scares squirrels, so they do not sit on underground belts.
  consider_all(surface.find_entities_filtered({area = area, type = {"transport-belt", "splitter"}}), "belt")
  consider_all(surface.find_entities_filtered({area = area, name = constants.feeder_entity_names}), "feeder")
  consider_all(surface.find_entities_filtered({area = area, type = {"container", "logistic-container"}}), "chest")

  return best, best_intent
end

---@param record SquirrelRecord
---@param state SquirrelState
---@param report RegionReport?
---@param tick integer
---@param origin_position MapPosition
---@return SquirrelTarget?
---@return SquirrelIntent?
local function find_local_target(record, state, report, tick, origin_position)
  local radius = intent_ops.state_local_target_radius(state)
  if not radius then
    return nil, nil
  end

  return scan_targets({
    record = record,
    state = state,
    report = report,
    tick = tick,
    origin_position = origin_position,
    radius = radius,
    max_distance_from_origin = radius,
    max_distance_from_home = intent_ops.state_wander_distance(state, report) + radius,
    inspect_bonus = 4
  })
end

---@param record SquirrelRecord
---@param state SquirrelState
---@param report RegionReport?
---@param tick integer
---@param origin_position MapPosition
---@return SquirrelTarget?
---@return SquirrelIntent?
local function find_excursion_target(record, state, report, tick, origin_position)
  local home_limit = intent_ops.state_wander_distance(state, report) + intent_ops.state_local_target_radius(state)

  return scan_targets({
    record = record,
    state = state,
    report = report,
    tick = tick,
    origin_position = origin_position,
    radius = home_limit,
    max_distance_from_home = home_limit,
    inspect_bonus = 0
  })
end

-- The next belt for a thief: one where it can sit, or an underground belt beside it.
---@param record SquirrelRecord
---@param state SquirrelState
---@param report RegionReport?
---@param tick integer
---@param origin_position MapPosition
---@param item_name string
---@param quality string?
---@return SquirrelTarget?
local function find_nearby_belt_target(record, state, report, tick, origin_position, item_name, quality)
  local surface = game.surfaces[record.surface_index]
  if not surface then
    return nil
  end

  local home_limit = intent_ops.state_wander_distance(state, report) + constants.squirrel_belt_handoff_radius
  local best

  ---@param entities LuaEntity[]
  local function consider_all(entities)
    for _, entity in ipairs(entities) do
      local opportunity = not is_left_alone(entity, "belt", tick) and item_choice.choose_belt_item(entity, item_name, false, quality)
      if opportunity and opportunity.item_name == item_name then
        local candidate = build_squirrel_target(record, opportunity, origin_position, constants.squirrel_belt_handoff_radius, home_limit)
        if candidate and (not best or candidate.score > best.score) then
          best = candidate
        end
      end
    end
  end

  local walk_area = position_util.square_around(origin_position, constants.squirrel_belt_handoff_radius)
  consider_all(surface.find_entities_filtered({area = walk_area, type = {"transport-belt", "splitter"}}))
  -- A squirrel does not sit on an underground belt, so it must reach the items from where it sits.
  local reach_area = position_util.square_around(origin_position, constants.squirrel_underground_belt_reach)
  consider_all(surface.find_entities_filtered({area = reach_area, type = "underground-belt"}))

  return best
end

return {
  find_local_target = find_local_target,
  find_excursion_target = find_excursion_target,
  find_nearby_belt_target = find_nearby_belt_target,
  intent_at = intent_at
}
