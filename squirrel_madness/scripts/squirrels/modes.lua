-- What a squirrel does next: idle, go home, retreat, roam, or approach a target. The caller has already
-- decided. Each of these functions ends what the squirrel did before. All can replace the entity, so
-- callers must read record.entity afterwards.
-- The other files that start an activity also use begin, so that nothing of the old one stays behind.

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

-- The variant for a mode, and the direction that the squirrel must face. Without one, it keeps its own.
---@param mode SquirrelMode
---@param intent SquirrelIntent?
---@param target SquirrelTarget?
---@return string
---@return defines.direction?
local function variant_for(mode, intent, target)
  if mode == "idle" then
    return constants.names.squirrel_sitting
  end
  if mode == "blocking" and target and target.target_type == "belt" then
    local name = intent == "inspect" and constants.names.squirrel_sitting or constants.names.squirrel_belt_crouching
    return name, target.entity.direction
  end
  return constants.names.squirrel
end

-- Ends what the squirrel did before and gives it the variant for what comes next.
-- The caller sets the times, and the destination of a walk. Returns the current entity.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param mode SquirrelMode
---@param intent SquirrelIntent?
---@param target SquirrelTarget?
---@return LuaEntity
local function begin(record, entity, mode, intent, target)
  belt_ops.clear_belt_ride(record)
  excursion.set_excursion_focus(record, nil, nil)
  record.feeder_nibbles_remaining = nil
  record.blocking_until_tick = nil
  record.destination = nil
  record.arrival_distance = nil
  record.mode = mode
  record.intent = intent
  record.target = target

  local variant_name, direction = variant_for(mode, intent, target)
  return variant_ops.ensure_entity_variant(record, variant_name, direction) or entity
end

-- The squirrel has the time to run straight to the destination, and the usual time for detours.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param destination MapPosition
---@param arrival_distance number
---@param tick integer
---@param target LuaEntity?
---@param radius number?
local function walk_to(record, entity, destination, arrival_distance, tick, target, radius)
  local straight_run = math.ceil(math2d.position.distance(entity.position, destination) / entity.speed)
  record.destination = position_ops.clone(destination)
  record.arrival_distance = arrival_distance
  record.action_due_tick = tick + constants.squirrel_move_timeout + straight_run
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  movement_ops.move_entity(entity, destination, target, radius)
end

-- Where the walk to a target ends. The game stops up to 0.7 tiles farther from the edge than the radius,
-- and then the squirrel wanders off. The reach is a little larger, so that the next update still finds the
-- squirrel there. A squirrel can walk onto a belt. Beside other entities, it finds no way to a chest with
-- a smaller radius.
local BELT_WALK = {radius = 0, reach = 0.8}
local WALK = {radius = 0.8, reach = 1.6}

-- Whether the squirrel is where its walk leads.
---@param record SquirrelRecord
---@param entity LuaEntity
---@return boolean
local function has_arrived(record, entity)
  if not record.destination then
    return false
  end

  local target = record.mode == "approach" and target_ops.resolve_target_reference(record.surface_index, record.target)
  if target then
    return position_ops.distance_to_edge(entity, target) <= record.arrival_distance
  end
  return position_ops.reached_position(entity, record.destination, record.arrival_distance)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function enter_idle(record, entity, tick)
  entity = begin(record, entity, "idle")
  record.action_due_tick = tick + roam_ops.idle_pause_duration(record)
  record.next_decision_tick = record.action_due_tick
  movement_ops.stop_entity(entity)
  render_ops.sync_render(record, entity)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function send_home(record, entity, tick)
  entity = begin(record, entity, "roam")
  stash_ops.set_record_stash(record, nil)
  walk_to(record, entity, record.home_position, 0.8, tick)
  render_ops.sync_render(record, entity)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function start_retreat(record, entity, tick)
  local stash = stash_ops.ensure_stash(record, record.carrying, record.home_position)
  entity = begin(record, entity, "retreat", "deposit", target_ops.serialize_target(stash, "stash"))
  walk_to(record, entity, stash and stash.position or record.home_position, constants.squirrel_stash_reach, tick, stash)
  render_ops.sync_render(record, entity)
end

-- Reads record.state, so set it first. With a focus, the squirrel roams towards it.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
---@param report RegionReport?
---@param focus SquirrelTarget?
---@param focus_intent SquirrelIntent?
local function start_roam(record, entity, tick, report, focus, focus_intent)
  entity = begin(record, entity, "roam")
  record.roam_step = (record.roam_step or 0) + 1
  ---@type MapPosition
  local destination = roam_ops.bounded_roam_destination(
    record,
    entity,
    intent_ops.state_wander_distance(record.state, report),
    focus and focus.position,
    record.state
  )

  local surface = game.surfaces[record.surface_index]
  if surface then
    destination = surface.find_non_colliding_position(constants.names.squirrel, destination, 4, 0.5, true) or destination
  end

  excursion.set_excursion_focus(record, focus, focus_intent)
  walk_to(record, entity, destination, 0.8, tick)
end

---@param record SquirrelRecord
---@param entity LuaEntity
---@param target SquirrelTarget
---@param intent SquirrelIntent?
---@param tick integer
local function start_target_run(record, entity, target, intent, tick)
  entity = begin(record, entity, "approach", intent, target)
  local walk = target.target_type == "belt" and BELT_WALK or WALK
  walk_to(record, entity, target.position, walk.reach, tick, target.entity, walk.radius)
end

-- The squirrel looks at a chest without a theft.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function start_inspection(record, entity, tick)
  entity = begin(record, entity, "inspect", record.intent, record.target)
  record.action_due_tick = tick + constants.squirrel_curious_pause_duration
  movement_ops.stop_entity(entity)
end

return {
  begin = begin,
  enter_idle = enter_idle,
  has_arrived = has_arrived,
  send_home = send_home,
  start_inspection = start_inspection,
  start_retreat = start_retreat,
  start_roam = start_roam,
  start_target_run = start_target_run
}
