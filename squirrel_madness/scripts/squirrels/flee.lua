-- The fear of a squirrel, and its flight from the engineer who scared it.

local constants = require("scripts.constants")
local math2d = require("math2d")
local belt_ops = require("scripts.squirrels.belt")
local excursion = require("scripts.squirrels.excursion")
local movement_ops = require("scripts.squirrels.movement")
local position_ops = require("scripts.squirrels.position")
local render_ops = require("scripts.squirrels.render")
local variant_ops = require("scripts.squirrels.variant")

---@param record SquirrelRecord?
---@param tick integer
---@return boolean?
local function squirrel_fear_is_active(record, tick)
  return record and record.fear_until_tick and tick < record.fear_until_tick
end

---@param record SquirrelRecord
---@param goal MapPosition?
local function set_flee_goal(record, goal)
  record.flee_goal_position = goal and position_ops.clone(goal) or nil
  record.flee_nearest_goal_distance = nil
  record.flee_nearest_goal_tick = nil
  record.flee_goal_min_distance_squared = nil
end

---@param record SquirrelRecord?
local function clear_squirrel_fear(record)
  if not record then
    return
  end

  record.feared_player_index = nil
  record.fear_until_tick = nil
  record.fear_position = nil
  set_flee_goal(record, nil)
end

---@param record SquirrelRecord?
---@param tick integer
---@return MapPosition.struct?
local function current_fear_position(record, tick)
  if not squirrel_fear_is_active(record, tick) then
    clear_squirrel_fear(record)
    return nil
  end

  local player_position = position_ops.player_position_for_index(record.surface_index, record.feared_player_index)
  if player_position then
    record.fear_position = position_ops.clone(player_position)
  end

  return record.fear_position and position_ops.clone(record.fear_position) or nil
end

---@param record SquirrelRecord?
---@param player LuaPlayer?
---@param tick integer
---@return integer?
local function set_squirrel_fear(record, player, tick)
  if not (record and player and player.valid) then
    return nil
  end

  record.feared_player_index = player.index
  record.fear_until_tick = tick + constants.squirrel_fear_duration
  record.fear_position = position_ops.clone(player.physical_position)
  return record.fear_until_tick
end

---@param record SquirrelRecord?
---@param entity LuaEntity?
---@param tick integer
local function reset_flee_progress(record, entity, tick)
  if not record then
    return
  end

  record.flee_last_progress_tick = tick
  record.flee_last_progress_position = entity and entity.valid and position_ops.clone(entity.position) or nil
end

---@param from_position MapPosition
---@param to_position MapPosition
---@return MapPosition.struct?
local function normalized_direction(from_position, to_position)
  local dx = to_position.x - from_position.x
  local dy = to_position.y - from_position.y
  local length = math.sqrt((dx * dx) + (dy * dy))

  if length < 0.01 then
    return nil
  end

  return {
    x = dx / length,
    y = dy / length
  }
end

---@param origin MapPosition
---@param direction MapPosition
---@return MapPosition.struct
local function flee_goal_in_direction(origin, direction)
  return {
    x = origin.x + (direction.x * constants.squirrel_flee_goal_distance),
    y = origin.y + (direction.y * constants.squirrel_flee_goal_distance)
  }
end

---@param record SquirrelRecord
---@param entity LuaEntity?
---@param avoid_position MapPosition
---@return MapPosition.struct
local function compute_flee_goal_position(record, entity, avoid_position)
  local origin = (entity and entity.valid and entity.position) or record.home_position
  local home_direction = normalized_direction(origin, record.home_position)
  local player_away_direction = normalized_direction(avoid_position, origin)
  local preferred_direction = home_direction or player_away_direction

  if not preferred_direction then
    local angle = ((((record.squirrel_id or 1) * 67) + ((record.roam_step or 0) * 31)) % 360) * (math.pi / 180)
    preferred_direction = {
      x = math.cos(angle),
      y = math.sin(angle)
    }
  end

  local goal = flee_goal_in_direction(origin, preferred_direction)

  if math2d.position.distance_squared(goal, avoid_position) < (constants.squirrel_flee_min_distance_from_player ^ 2) then
    goal = flee_goal_in_direction(origin, player_away_direction or preferred_direction)
  end

  return goal
end

-- The place becomes the goal. When the engineer is already near, the squirrel flees again
-- only when the engineer comes closer than now.
---@param record SquirrelRecord
---@param origin MapPosition
---@param avoid_position MapPosition
local function rest_in_place(record, origin, avoid_position)
  set_flee_goal(record, origin)
  record.flee_goal_min_distance_squared = math.min(
    constants.squirrel_flee_min_distance_from_player ^ 2,
    math2d.position.distance_squared(origin, avoid_position)
  )
end

---@param record SquirrelRecord
---@param entity LuaEntity?
---@param avoid_position MapPosition
---@return MapPosition.struct
local function flee_goal_position(record, entity, avoid_position)
  local current_goal = record.flee_goal_position
  if current_goal and avoid_position then
    local min_distance_squared = record.flee_goal_min_distance_squared or (constants.squirrel_flee_min_distance_from_player ^ 2)
    if math2d.position.distance_squared(current_goal, avoid_position) >= min_distance_squared then
      return position_ops.clone(current_goal)
    end
  elseif current_goal then
    return position_ops.clone(current_goal)
  end

  local computed_goal = compute_flee_goal_position(record, entity, avoid_position)
  set_flee_goal(record, computed_goal)
  return computed_goal
end

---@param record SquirrelRecord
---@param origin MapPosition
---@param goal MapPosition
---@param avoid_position MapPosition
---@return MapPosition?
local function next_flee_step(record, origin, goal, avoid_position)
  local goal_direction = normalized_direction(origin, goal)

  if not goal_direction then
    return nil
  end

  local base_angle = math.atan2(goal_direction.y, goal_direction.x)
  local surface = game.surfaces[record.surface_index]
  local candidate_offsets = {0, 0.35, -0.35, 0.7, -0.7, 1.05, -1.05, 1.4, -1.4}
  local best_candidate
  local best_score

  for _, angle_offset in ipairs(candidate_offsets) do
    local angle = base_angle + angle_offset
    local candidate = position_ops.with_offset(origin, angle, constants.squirrel_flee_step_distance)

    if surface then
      local resolved = surface.find_non_colliding_position(constants.names.squirrel, candidate, 1.5, 0.25, true)
      if
        resolved
        and math2d.position.distance_squared(resolved, avoid_position) > math2d.position.distance_squared(origin, avoid_position)
        and math2d.position.distance_squared(resolved, origin) >= (constants.squirrel_flee_min_step_distance ^ 2)
      then
        local score = math2d.position.distance_squared(resolved, goal)
        if not best_candidate or score < best_score then
          best_candidate = resolved
          best_score = score
        end
      end
    else
      return candidate
    end
  end

  return best_candidate
end

-- A detour around an obstacle brings the squirrel no nearer to its goal for a while.
---@param record SquirrelRecord
---@param origin MapPosition
---@param goal MapPosition
---@param tick integer
---@return boolean
local function detour_takes_too_long(record, origin, goal, tick)
  local distance = math2d.position.distance(origin, goal)
  local nearest = record.flee_nearest_goal_distance
  if not nearest or distance <= nearest - constants.squirrel_flee_progress_distance then
    record.flee_nearest_goal_distance = distance
    record.flee_nearest_goal_tick = tick
    return false
  end

  return tick >= record.flee_nearest_goal_tick + constants.squirrel_flee_detour_ticks
end

---@param record SquirrelRecord
---@param entity LuaEntity?
---@param avoid_position MapPosition
---@param tick integer
---@return MapPosition?
local function flee_destination(record, entity, avoid_position, tick)
  local origin = (entity and entity.valid and entity.position) or record.home_position
  local goal = flee_goal_position(record, entity, avoid_position)
  if math2d.position.distance_squared(origin, goal) < (constants.squirrel_flee_step_distance ^ 2) then
    return nil
  end

  if detour_takes_too_long(record, origin, goal, tick) then
    rest_in_place(record, origin, avoid_position)
    return nil
  end

  local destination = next_flee_step(record, origin, goal, avoid_position)
  local away_direction = normalized_direction(avoid_position, origin)
  if destination or not away_direction then
    return destination
  end

  -- Every step toward the goal is blocked or leads closer to the engineer.
  set_flee_goal(record, flee_goal_in_direction(origin, away_direction))
  return next_flee_step(record, origin, record.flee_goal_position --[[@as MapPosition.struct]], avoid_position)
end

---@param record SquirrelRecord?
---@param entity LuaEntity?
---@param tick integer
---@return boolean
local function flee_is_stuck(record, entity, tick)
  if not (record and entity and entity.valid and record.mode == "flee") then
    return false
  end

  local last_position = record.flee_last_progress_position
  if not last_position then
    reset_flee_progress(record, entity, tick)
    return false
  end

  if math2d.position.distance_squared(entity.position, last_position) >= (constants.squirrel_flee_progress_distance ^ 2) then
    reset_flee_progress(record, entity, tick)
    return false
  end

  return tick >= ((record.flee_last_progress_tick or tick) + constants.squirrel_flee_stuck_ticks)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
---@param avoid_position MapPosition
local function start_flee(record, entity, tick, avoid_position)
  entity = variant_ops.ensure_entity_variant(record, constants.names.squirrel) or entity
  belt_ops.clear_belt_ride(record)
  record.roam_step = (record.roam_step or 0) + 1
  record.mode = "flee"
  record.intent = nil
  record.target = nil
  excursion.set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.destination = flee_destination(record, entity, avoid_position, tick)
  record.arrival_distance = 0.6
  record.blocking_until_tick = nil
  record.action_due_tick = math.min(
    tick + constants.squirrel_flee_repath_interval,
    record.fear_until_tick or (tick + constants.squirrel_flee_repath_interval)
  )
  record.next_decision_tick = record.action_due_tick
  reset_flee_progress(record, entity, tick)
  if not record.destination then
    movement_ops.stop_entity(entity)
    render_ops.sync_render(record, entity)
    return
  end

  movement_ops.move_entity(entity, record.destination)
  render_ops.sync_render(record, entity)
end

return {
  clear_squirrel_fear = clear_squirrel_fear,
  current_fear_position = current_fear_position,
  set_squirrel_fear = set_squirrel_fear,
  flee_is_stuck = flee_is_stuck,
  start_flee = start_flee
}
