local constants = require("scripts.constants")
local render_ops = require("scripts.squirrels.render")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

---@param direction defines.direction
---@return MapPosition.struct
local function belt_direction_vector(direction)
  if direction == defines.direction.north then
    return {x = 0, y = -1}
  end

  if direction == defines.direction.south then
    return {x = 0, y = 1}
  end

  if direction == defines.direction.west then
    return {x = -1, y = 0}
  end

  return {x = 1, y = 0}
end

---@param direction defines.direction
---@return MapPosition.struct
local function belt_perpendicular_vector(direction)
  local forward = belt_direction_vector(direction)
  return {x = -forward.y, y = forward.x}
end

---@param line_index integer?
---@param squirrel_id integer?
---@return number
local function belt_lane_offset(line_index, squirrel_id)
  local lane_selector = line_index or (((squirrel_id or 1) % 2) + 1)
  if lane_selector % 2 == 0 then
    return constants.squirrel_belt_lane_offset
  end

  return -constants.squirrel_belt_lane_offset
end

-- A splitter is two belts wide. The lines 1, 2, 5, and 6 are on its left half, the others on its right half.
---@param belt_entity LuaEntity
---@param line_index integer
---@return number offset to the right of the middle of the entity
local function splitter_half_offset(belt_entity, line_index)
  if belt_entity.type ~= "splitter" then
    return 0
  end

  return math.floor((line_index - 1) / 2) % 2 == 0 and -0.5 or 0.5
end

-- The half of the next entity that continues the path of a squirrel. Belts feed a splitter only from
-- behind, so both entities have the same direction.
---@param next_belt LuaEntity
---@param belt_entity LuaEntity
---@param half_offset number? the half of belt_entity where the squirrel sits
---@return number offset to the right of the middle of next_belt
local function continued_half_offset(next_belt, belt_entity, half_offset)
  if next_belt.type ~= "splitter" then
    return 0
  end

  local perpendicular = belt_perpendicular_vector(next_belt.direction)
  local path_offset = (belt_entity.position.x - next_belt.position.x) * perpendicular.x
    + (belt_entity.position.y - next_belt.position.y) * perpendicular.y
    + (half_offset or 0)
  return path_offset < 0 and -0.5 or 0.5
end

---@param belt_entity LuaEntity
---@param progress number
---@param line_index integer?
---@param squirrel_id integer?
---@param half_offset number? nil in a ride from a save of an older version
---@return {x: number, y: number}
local function belt_world_position(belt_entity, progress, line_index, squirrel_id, half_offset)
  local forward = belt_direction_vector(belt_entity.direction)
  local perpendicular = belt_perpendicular_vector(belt_entity.direction)
  local lateral_offset = belt_lane_offset(line_index, squirrel_id) + (half_offset or 0)

  return {
    x = belt_entity.position.x + (forward.x * progress) + (perpendicular.x * lateral_offset),
    y = belt_entity.position.y + (forward.y * progress) + (perpendicular.y * lateral_offset)
  }
end

---@param record SquirrelRecord?
---@param active boolean
local function set_record_belt_rider(record, active)
  if not record then
    return
  end

  local riders = storage_ops.get_active_belt_riders()
  if active then
    riders[record.squirrel_id] = true
  else
    riders[record.squirrel_id] = nil
  end
end

---@param belt_entity LuaEntity?
---@param blocked boolean
local function set_belt_block_state(belt_entity, blocked)
  if not (belt_entity and belt_entity.valid and target_ops.BELT_TYPES[belt_entity.type]) then
    return
  end

  local counts = storage_ops.get_belt_block_counts()
  local key = target_ops.target_key(belt_entity)
  local current = counts[key] or 0

  if blocked then
    counts[key] = current + 1
    if current == 0 then
      belt_entity.disabled_by_script = true
    end
    return
  end

  if current <= 1 then
    counts[key] = nil
    belt_entity.disabled_by_script = false
    return
  end

  counts[key] = current - 1
end

-- Ends the block of the belt under a squirrel. When the belt is gone, belt_entity is nil or a new belt on the
-- same tile. Then the count of the old belt goes away for all its squirrels, and the new belt stays as it is.
---@param ride BeltRide
---@param belt_entity LuaEntity?
local function release_ridden_belt(ride, belt_entity)
  if belt_entity and belt_entity.unit_number == ride.belt.unit_number then
    set_belt_block_state(belt_entity, false)
  else
    storage_ops.get_belt_block_counts()[tostring(ride.belt.unit_number)] = nil
  end
end

-- Removes the counts of belts without a squirrel, which older versions left behind.
local function forget_unused_belt_blocks()
  local used = {} ---@type table<string, true>
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    if record.belt_ride then
      used[tostring(record.belt_ride.belt.unit_number)] = true
    end
  end

  local counts = storage_ops.get_belt_block_counts()
  for key in pairs(counts) do
    if not used[key] then
      counts[key] = nil
    end
  end
end

---@param belt_entity LuaEntity?
---@return LuaEntity?
local function belt_output_entity(belt_entity)
  if not (belt_entity and belt_entity.valid and target_ops.BELT_TYPES[belt_entity.type]) then
    return nil
  end

  local neighbours = belt_entity.belt_neighbours
  local outputs = neighbours and neighbours.outputs or nil
  if outputs and outputs[1] and outputs[1].valid then
    return outputs[1]
  end

  if belt_entity.type == "underground-belt" and belt_entity.belt_to_ground_type == "input" then
    return belt_entity.underground_belt_neighbour
  end

  return nil
end

---@param record SquirrelRecord?
local function clear_belt_ride(record)
  if not (record and record.belt_ride) then
    return
  end

  local belt_entity = target_ops.resolve_target_reference(record.surface_index, record.belt_ride.belt)
  release_ridden_belt(record.belt_ride, belt_entity)

  record.belt_ride = nil
  set_record_belt_rider(record, false)
end

---@param record SquirrelRecord?
---@param belt_entity LuaEntity?
local function refresh_belt_target_from_ride(record, belt_entity)
  if not (record and belt_entity and belt_entity.valid) then
    return
  end

  local current_target = record.target or {}
  record.target = target_ops.serialize_target(
    belt_entity,
    "belt",
    current_target.item_name,
    current_target.count or 1
  )
  record.target.line_index = current_target.line_index or 1
end

---@class BeltRide
---@field belt SquirrelTarget the belt under the squirrel
---@field line_index integer the line of the item on the belt where the ride began
---@field half_offset number? the half of a splitter where the squirrel sits, 0 on other belts
---@field progress number
---@field last_tick integer

---@param record SquirrelRecord?
---@param entity LuaEntity?
---@param belt_entity LuaEntity?
---@param tick integer
local function begin_belt_ride(record, entity, belt_entity, tick)
  if not (record and entity and entity.valid and belt_entity and belt_entity.valid) then
    return
  end

  clear_belt_ride(record)

  local line_index = record.target and record.target.line_index or 1
  record.belt_ride = {
    belt = target_ops.serialize_target(belt_entity, "belt", nil, 1) --[[@as SquirrelTarget]],
    line_index = line_index,
    half_offset = splitter_half_offset(belt_entity, line_index),
    progress = constants.squirrel_belt_ride_start_progress,
    last_tick = tick
  }
  set_record_belt_rider(record, true)
  set_belt_block_state(belt_entity, true)
  entity.teleport(belt_world_position(
    belt_entity,
    record.belt_ride.progress,
    record.belt_ride.line_index,
    record.squirrel_id,
    record.belt_ride.half_offset
  ))
  refresh_belt_target_from_ride(record, belt_entity)
end

---@param record SquirrelRecord?
---@param entity LuaEntity?
---@param tick integer
---@return boolean
local function advance_belt_ride(record, entity, tick)
  if not (record and entity and entity.valid and record.belt_ride) then
    return false
  end

  local ride = record.belt_ride ---@type BeltRide
  local belt_entity = target_ops.resolve_target_reference(record.surface_index, ride.belt)
  if not (belt_entity and belt_entity.valid and target_ops.BELT_TYPES[belt_entity.type]) then
    clear_belt_ride(record)
    return false
  end

  ---@type number
  local delta = math.max(0, tick - (ride.last_tick or tick))
  local progress = (ride.progress or constants.squirrel_belt_ride_start_progress)
    + (delta * constants.squirrel_belt_ride_speed)

  while progress > constants.squirrel_belt_ride_end_progress do
    local overflow = progress - constants.squirrel_belt_ride_end_progress
    local next_belt = belt_output_entity(belt_entity)
    if not (next_belt and next_belt.valid and target_ops.BELT_TYPES[next_belt.type]) then
      progress = constants.squirrel_belt_ride_end_progress
      break
    end

    release_ridden_belt(ride, belt_entity)
    -- The line belongs to the belt where the ride began. On the next belts, only its side counts.
    ride.half_offset = continued_half_offset(next_belt, belt_entity, ride.half_offset)
    belt_entity = next_belt
    set_belt_block_state(belt_entity, true)
    ride.belt = target_ops.serialize_target(belt_entity, "belt", nil, 1)
    progress = constants.squirrel_belt_ride_start_progress + overflow
    refresh_belt_target_from_ride(record, belt_entity)
  end

  ride.progress = progress
  ride.last_tick = tick
  entity.direction = belt_entity.direction
  entity.orientation = render_ops.direction_to_orientation(belt_entity.direction)
  entity.teleport(belt_world_position(
    belt_entity,
    progress,
    ride.line_index,
    record.squirrel_id,
    ride.half_offset
  ))
  return true
end

-- Takes items of one quality: the given one, or else the first that it finds.
-- Returns the count and the quality.
---@param belt_entity LuaEntity
---@param item_name string
---@param count integer?
---@param quality string?
---@return integer
---@return string?
local function remove_belt_item(belt_entity, item_name, count, quality)
  local max_line_index = math.min(belt_entity.get_max_transport_line_index() --[[@as integer]], constants.squirrel_transport_line_scan_limit)

  for line_index = 1, max_line_index do
    local line = belt_entity.get_transport_line(line_index --[[@as defines.transport_line]])

    if line and line.valid then
      for _, item in ipairs(line.get_contents()) do
        if item.name == item_name and (not quality or item.quality == quality) then
          return line.remove_item({name = item_name, count = count or 1, quality = item.quality}), item.quality
        end
      end
    end
  end

  return 0
end

---@param tick integer
local function advance_active_belt_riders(tick)
  for squirrel_id in pairs(storage_ops.get_active_belt_riders()) do
    local record = storage_ops.get_squirrel_store()[squirrel_id]
    local entity = record and target_ops.resolve_entity_reference(record.entity) or nil

    if
      record
      and entity
      and entity.valid
      and record.mode == "blocking"
      and record.target
      and record.target.target_type == "belt"
      and record.belt_ride
    then
      advance_belt_ride(record, entity, tick)
    elseif record then
      clear_belt_ride(record)
    else
      storage_ops.get_active_belt_riders()[squirrel_id] = nil
    end
  end
end

return {
  clear_belt_ride = clear_belt_ride,
  begin_belt_ride = begin_belt_ride,
  advance_belt_ride = advance_belt_ride,
  remove_belt_item = remove_belt_item,
  advance_active_belt_riders = advance_active_belt_riders,
  forget_unused_belt_blocks = forget_unused_belt_blocks
}
