local belt_ops = require("scripts.squirrels.belt")
local movement_ops = require("scripts.squirrels.movement")
local position_ops = require("scripts.squirrels.position")
local render_ops = require("scripts.squirrels.render")
local stash_ops = require("scripts.squirrels.stash")
local state_ops = require("scripts.squirrels.state")
local storage_ops = require("scripts.squirrels.storage")

local clear_belt_ride = belt_ops.clear_belt_ride
local stop_entity = movement_ops.stop_entity
local clone_position = position_ops.clone
local destroy_render = render_ops.destroy_render
local set_record_stash = stash_ops.set_record_stash
local get_region_activity = state_ops.get_region_activity
local region_key = storage_ops.region_key
local get_squirrel_store = storage_ops.get_squirrel_store
local next_squirrel_id = storage_ops.next_squirrel_id
local get_surface_region_index = storage_ops.get_surface_region_index
local get_region_squirrel_entry = storage_ops.get_region_squirrel_entry
local get_entity_squirrel_index = storage_ops.get_entity_squirrel_index
local get_stash_target_counts = storage_ops.get_stash_target_counts

local function replace_record_entity(record, replacement)
  if not (record and replacement and replacement.valid and replacement.unit_number) then
    return nil
  end

  local old_unit_number = record.entity_unit_number
  if old_unit_number then
    get_entity_squirrel_index()[old_unit_number] = nil
  end

  record.entity = replacement
  record.entity_unit_number = replacement.unit_number
  get_entity_squirrel_index()[replacement.unit_number] = record.squirrel_id
  return replacement
end

local function index_record(record)
  if not record then
    return
  end

  local region_entry = get_region_squirrel_entry(record.surface_index, record.region_x, record.region_y)
  if not region_entry.ids[record.squirrel_id] then
    region_entry.ids[record.squirrel_id] = true
    region_entry.count = region_entry.count + 1
  end

  if record.entity_unit_number then
    get_entity_squirrel_index()[record.entity_unit_number] = record.squirrel_id
  end

  if record.stash_id then
    local target_counts = get_stash_target_counts()
    target_counts[record.stash_id] = (target_counts[record.stash_id] or 0) + 1
  end
end

local function unindex_record(record)
  if not record then
    return
  end

  local surface_index = record.surface_index
  local region_x = record.region_x
  local region_y = record.region_y
  local region_entry = get_region_squirrel_entry(surface_index, region_x, region_y)

  if region_entry.ids[record.squirrel_id] then
    region_entry.ids[record.squirrel_id] = nil
    region_entry.count = math.max(0, region_entry.count - 1)
  end

  if region_entry.count == 0 then
    get_surface_region_index(surface_index)[region_key(region_x, region_y)] = nil
  end

  if record.entity_unit_number then
    get_entity_squirrel_index()[record.entity_unit_number] = nil
  end

  set_record_stash(record, nil)
end

local function remove_record(squirrel_id)
  local records = get_squirrel_store()
  local record = records[squirrel_id]
  if not record then
    return
  end

  clear_belt_ride(record)
  destroy_render(record)
  unindex_record(record)
  records[squirrel_id] = nil
end

local function create_record(entity, home_position, region_x, region_y, tick)
  if not (entity and entity.valid) then
    return nil
  end

  local squirrel_id = next_squirrel_id()
  local record = {
    squirrel_id = squirrel_id,
    entity = entity,
    entity_unit_number = entity.unit_number,
    surface_index = entity.surface.index,
    home_position = clone_position(home_position),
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

  get_squirrel_store()[squirrel_id] = record
  index_record(record)
  get_region_activity(entity.surface.index, region_x, region_y).last_spawn_tick = tick
  stop_entity(entity)
  return record
end

local M = {}

M.create_record = create_record
M.remove_record = remove_record
M.replace_record_entity = replace_record_entity
M.index_record = index_record
M.unindex_record = unindex_record

return M
