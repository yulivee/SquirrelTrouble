local constants = require("scripts.constants")
local belt_ops = require("scripts.squirrels.belt")
local movement_ops = require("scripts.squirrels.movement")
local position_ops = require("scripts.squirrels.position")
local render_ops = require("scripts.squirrels.render")
local stash_ops = require("scripts.squirrels.stash")
local state_ops = require("scripts.squirrels.state")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

---@alias SquirrelMode "idle"|"roam"|"approach"|"inspect"|"blocking"|"retreat"|"flee"

-- Everything that the mod stores about one squirrel.
---@class SquirrelRecord
---@field squirrel_id integer
---@field entity LuaEntity can be invalid
---@field entity_unit_number integer?
---@field surface_index integer
---@field region_x integer
---@field region_y integer
---@field home_position MapPosition.struct
---@field relocated true? a player relocated the squirrel, so it stays when no player is near
---@field state SquirrelState
---@field mode SquirrelMode
---@field intent SquirrelIntent? nil in the mode "blocking" means "steal"
---@field target SquirrelTarget?
---@field carrying CarriedItems?
---@field destination MapPosition.struct?
---@field arrival_distance number?
---@field excursion_target SquirrelTarget?
---@field excursion_intent SquirrelIntent?
---@field next_decision_tick integer
---@field action_due_tick integer
---@field last_action_tick integer
---@field blocking_until_tick integer?
---@field last_loot_name string?
---@field stash_id integer?
---@field belt_pose_render_id nil
---@field render_id LuaRenderObject?
---@field render_count_id LuaRenderObject?
---@field roam_step integer?
---@field feeder_nibbles_remaining integer?
---@field belt_ride BeltRide?
---@field feared_player_index integer?
---@field fear_until_tick integer?
---@field fear_position MapPosition.struct?
---@field flight_goal_position MapPosition.struct?
---@field flight_nearest_goal_distance number? the least distance to the goal so far
---@field flight_nearest_goal_tick integer? when the squirrel reached that distance
---@field flight_goal_min_distance_squared number? how near the engineer can come to the goal; nil means the default distance
---@field flee_last_progress_tick integer?
---@field flee_last_progress_position MapPosition.struct?

---@param entity LuaEntity?
---@return boolean?
---@return_cast entity LuaEntity
local function is_squirrel_entity(entity)
  return entity and entity.valid and constants.squirrel_entity_names[entity.name] == true
end

---@param entity LuaEntity?
---@return integer?
local function id_for_entity(entity)
  if not (is_squirrel_entity(entity) and entity.unit_number) then
    return nil
  end

  return storage_ops.get_entity_squirrel_index()[entity.unit_number]
end

---@param entity LuaEntity?
---@return SquirrelRecord?
local function for_entity(entity)
  return (storage_ops.find_squirrel(id_for_entity(entity)))
end

---@return LuaForce
local function ensure_squirrel_force()
  local force = game.forces[constants.squirrel_force_name]
  if not force then
    force = game.create_force(constants.squirrel_force_name)
  end

  for _, other_force in pairs(game.forces) do
    if other_force.valid and other_force.name ~= force.name then
      local allied = other_force.name == "enemy" or other_force.name == "neutral"
      force.set_friend(other_force, allied)
      other_force.set_friend(force, allied)
      force.set_cease_fire(other_force, allied)
      other_force.set_cease_fire(force, allied)
    end
  end

  return force
end

---@param record SquirrelRecord?
---@param replacement LuaEntity?
---@return LuaEntity?
local function replace_record_entity(record, replacement)
  if not (record and replacement and replacement.valid and replacement.unit_number) then
    return nil
  end

  local old_unit_number = record.entity_unit_number
  if old_unit_number then
    storage_ops.get_entity_squirrel_index()[old_unit_number] = nil
  end

  record.entity = replacement
  record.entity_unit_number = replacement.unit_number
  storage_ops.get_entity_squirrel_index()[replacement.unit_number] = record.squirrel_id
  return replacement
end

---@param record SquirrelRecord?
local function index_record(record)
  if not record then
    return
  end

  local region_entry = storage_ops.get_region_squirrel_entry(record.surface_index, record.region_x, record.region_y)
  if not region_entry.ids[record.squirrel_id] then
    region_entry.ids[record.squirrel_id] = true
    region_entry.count = region_entry.count + 1
  end

  if record.entity_unit_number then
    storage_ops.get_entity_squirrel_index()[record.entity_unit_number] = record.squirrel_id
  end
end

-- Saves from before 2026-04-10 have squirrels, but not the two indexes. A squirrel whose entity is gone goes in too:
-- it leaves with its record, after its loot is dropped.
local function index_all_records()
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local entity = target_ops.resolve_entity_reference(record.entity)
    if entity then
      record.entity_unit_number = entity.unit_number
    end
    index_record(record)
  end
end

---@param record SquirrelRecord?
local function unindex_record(record)
  if not record then
    return
  end

  local surface_index = record.surface_index
  local region_x = record.region_x
  local region_y = record.region_y
  local region_entry = storage_ops.get_region_squirrel_entry(surface_index, region_x, region_y)

  if region_entry.ids[record.squirrel_id] then
    region_entry.ids[record.squirrel_id] = nil
    region_entry.count = math.max(0, region_entry.count - 1)
  end

  if region_entry.count == 0 then
    storage_ops.get_surface_region_index(surface_index)[storage_ops.region_key(region_x, region_y)] = nil
  end

  if record.entity_unit_number then
    storage_ops.get_entity_squirrel_index()[record.entity_unit_number] = nil
  end

  stash_ops.set_record_stash(record, nil)
end

---@param squirrel_id integer
local function remove_record(squirrel_id)
  local records = storage_ops.get_squirrel_store()
  local record = records[squirrel_id]
  if not record then
    return
  end

  belt_ops.clear_belt_ride(record)
  render_ops.destroy_render(record)
  unindex_record(record)
  records[squirrel_id] = nil
end

---@param entity LuaEntity?
---@param home_position MapPosition
---@param region_x integer
---@param region_y integer
---@param tick integer
---@return SquirrelRecord?
local function create_record(entity, home_position, region_x, region_y, tick)
  if not (entity and entity.valid) then
    return nil
  end

  local squirrel_id = storage_ops.next_squirrel_id()
  local record = {
    squirrel_id = squirrel_id,
    entity = entity,
    entity_unit_number = entity.unit_number,
    surface_index = entity.surface.index,
    home_position = position_ops.clone(home_position),
    region_x = region_x,
    region_y = region_y,
    state = "calm",
    mode = "idle",
    intent = nil,
    target = nil,
    carrying = nil,
    destination = nil,
    excursion_target = nil,
    excursion_intent = nil,
    next_decision_tick = tick,
    action_due_tick = tick,
    last_action_tick = 0,
    last_loot_name = nil,
    stash_id = nil,
    belt_pose_render_id = nil,
    render_id = nil,
    render_count_id = nil,
    roam_step = 0,
    arrival_distance = nil,
    blocking_until_tick = nil,
    feeder_nibbles_remaining = nil,
    belt_ride = nil,
    feared_player_index = nil,
    fear_until_tick = nil,
    fear_position = nil
  }

  storage_ops.get_squirrel_store()[squirrel_id] = record
  index_record(record)
  state_ops.get_region_activity(entity.surface.index, region_x, region_y).last_spawn_tick = tick
  movement_ops.stop_entity(entity)
  return record
end

local M = {}

M.is_squirrel_entity = is_squirrel_entity
M.id_for_entity = id_for_entity
M.for_entity = for_entity
M.ensure_squirrel_force = ensure_squirrel_force
M.create_record = create_record
M.remove_record = remove_record
M.replace_record_entity = replace_record_entity
M.index_record = index_record
M.index_all_records = index_all_records
M.unindex_record = unindex_record

return M
