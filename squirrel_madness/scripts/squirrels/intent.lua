-- What a squirrel does in each state: how far it goes from home, how far it looks for targets,
-- and what it may do with them.

local constants = require("scripts.constants")

---@alias SquirrelIntent "feed"|"inspect"|"steal"|"deposit"

---@param state SquirrelState
---@param report RegionReport?
---@return number
local function state_wander_distance(state, report)
  local base = constants.squirrel_home_wander_distance

  if state == "curious" then
    base = constants.squirrel_curious_wander_distance
  elseif state == "mischievous" then
    base = constants.squirrel_mischievous_wander_distance
  elseif state == "agitated" then
    base = constants.squirrel_agitated_wander_distance
  elseif state == "grieving" then
    base = constants.squirrel_grieving_wander_distance
  end

  if report then
    base = base + math.min(report.habitat_pressure / 30, 6)
  end

  return base
end

---@param state SquirrelState
---@return number?
local function state_local_target_radius(state)
  if state == "calm" then
    return constants.squirrel_calm_local_target_radius
  elseif state == "curious" then
    return constants.squirrel_curious_local_target_radius
  elseif state == "mischievous" then
    return constants.squirrel_mischievous_local_target_radius
  elseif state == "agitated" then
    return constants.squirrel_agitated_local_target_radius
  elseif state == "grieving" then
    return constants.squirrel_grieving_local_target_radius
  end

  return nil
end

-- What the squirrel does with the target ("feed", "inspect", or "steal"), or nil when it leaves the
-- target alone. theft_available is the answer of cooldowns.theft_is_available; the state and the
-- habitat pressure are checked here.
---@param state SquirrelState
---@param report RegionReport?
---@param target_type SquirrelTargetType
---@param theft_available boolean
---@return SquirrelIntent?
local function local_target_intent(state, report, target_type, theft_available)
  if target_type == "feeder" then
    return "feed"
  end

  if state == "calm" or state == "curious" then
    return target_type == "belt" and "inspect" or nil
  end

  if theft_available then
    if target_type == "belt" then
      return "steal"
    end

    if target_type == "chest" and report and report.habitat_pressure >= constants.squirrel_chest_pressure_threshold then
      return "steal"
    end
  end

  return target_type == "belt" and "inspect" or nil
end

return {
  state_wander_distance = state_wander_distance,
  state_local_target_radius = state_local_target_radius,
  local_target_intent = local_target_intent
}
