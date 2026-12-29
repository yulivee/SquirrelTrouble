local constants = require("scripts.constants")
local math2d = require("math2d")
local render_ops = require("scripts.squirrels.render")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

-- The first lines of a belt begin at its back: two, or four on a splitter, which is two belts wide. The
-- others are the front lines of a splitter, or the tunnel of an underground belt.
---@param belt_entity LuaEntity
---@return integer
local function lines_at_back(belt_entity)
  return belt_entity.type == "splitter" and 4 or 2
end

-- Where a squirrel enters a line when it comes from the given place: the distance to the end of the line, and
-- how far beside the line the place is. A line usually begins where the one before ends. But the lines
-- within a splitter overlap, and a belt can lead into the side of another one.
---@param line LuaTransportLine
---@param place MapPosition
---@return number remaining
---@return number distance
local function line_entry(line, place)
  local front = line.get_line_item_position(0)
  local along = math2d.position.subtract(line.get_line_item_position(line.line_length), front)
  local entry = math2d.position.subtract(place, front)
  local share = (entry.x * along.x + entry.y * along.y) / (along.x * along.x + along.y * along.y)
  local remaining = line.line_length * math.max(0, math.min(1, share))
  return remaining, math2d.position.distance(place, line.get_line_item_position(remaining))
end

-- The line of the next belts that begins nearest to the end of the given line.
---@param line LuaTransportLine
---@param next_belts LuaEntity[]
---@return LuaTransportLine?
local function nearest_line(line, next_belts)
  local place = line.get_line_item_position(0)
  local nearest ---@type LuaTransportLine?
  local nearest_distance = math.huge
  for _, next_belt in ipairs(next_belts) do
    if target_ops.BELT_TYPES[next_belt.type] then
      for line_index = 1, lines_at_back(next_belt) do
        local candidate = next_belt.get_transport_line(line_index --[[@as defines.transport_line]])
        local _, distance = line_entry(candidate, place)
        if distance < nearest_distance then
          nearest, nearest_distance = candidate, distance
        end
      end
    end
  end

  return nearest
end

-- The line that continues the path of a squirrel, or nil at the end of the belts.
-- LuaTransportLine::output_lines does not help: it is empty as soon as the game has joined the lines of
-- several belts, about 90 ticks after they were built.
---@param line LuaTransportLine
---@return LuaTransportLine?
local function next_line(line)
  local belt_entity = line.owner
  local line_index = line.index --[[@as integer]]
  local is_at_back = line_index <= lines_at_back(belt_entity)
  if belt_entity.type == "splitter" and is_at_back then
    return belt_entity.get_transport_line((line_index + 4) --[[@as defines.transport_line]])
  end

  return nearest_line(line, belt_entity.belt_neighbours.outputs)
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
---@field line_index integer the transport line of this belt that carries the squirrel
---@field remaining number the distance to the end of this line
---@field last_tick integer

-- For rides from saves of older versions. They stored the line where the ride began, the half of a
-- splitter, and the distance from the middle of the belt.
local function convert_old_rides()
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local ride = record.belt_ride --[[@as {line_index: integer, half_offset: number?, progress: number?, remaining: number}?]]
    if ride and ride.progress then
      ride.line_index = (ride.line_index - 1) % 2 + ((ride.half_offset or 0) > 0 and 3 or 1)
      ride.remaining = 0.5 - ride.progress
      ride.progress = nil
      ride.half_offset = nil
    end
  end
end

---@param record SquirrelRecord?
---@param entity LuaEntity?
---@param belt_entity LuaEntity?
---@param tick integer
local function begin_belt_ride(record, entity, belt_entity, tick)
  if not (record and entity and entity.valid and belt_entity and belt_entity.valid) then
    return
  end

  clear_belt_ride(record)

  local item_line_index = record.target and record.target.line_index or 1
  local line_index = (item_line_index - 1) % lines_at_back(belt_entity) + 1
  local line = belt_entity.get_transport_line(line_index --[[@as defines.transport_line]])
  record.belt_ride = {
    belt = target_ops.serialize_target(belt_entity, "belt", nil, 1) --[[@as SquirrelTarget]],
    line_index = line_index,
    remaining = line.line_length - constants.squirrel_belt_ride_edge_distance,
    last_tick = tick
  }
  set_record_belt_rider(record, true)
  set_belt_block_state(belt_entity, true)
  entity.teleport(line.get_line_item_position(record.belt_ride.remaining))
  refresh_belt_target_from_ride(record, belt_entity)
end

-- Puts the ride on the next line, which can belong to the same belt.
---@param record SquirrelRecord
---@param ride BeltRide
---@param previous_line LuaTransportLine
---@param line LuaTransportLine
local function enter_line(record, ride, previous_line, line)
  local belt_entity = previous_line.owner
  ride.line_index = line.index --[[@as integer]]
  ride.remaining = line_entry(line, previous_line.get_line_item_position(0))
  if line.owner == belt_entity then
    return
  end

  release_ridden_belt(ride, belt_entity)
  set_belt_block_state(line.owner, true)
  ride.belt = target_ops.serialize_target(line.owner, "belt", nil, 1) --[[@as SquirrelTarget]]
  refresh_belt_target_from_ride(record, line.owner)
end

-- A squirrel that is not at its place on the line glides there: a line can begin beside the end of the
-- one before, for example when a belt leads into the side of another one.
---@param entity LuaEntity
---@param place MapPosition
---@param reach number
local function glide_to(entity, place, reach)
  local offset = math2d.position.subtract(place, entity.position)
  local distance = math2d.vector.length(offset)
  if distance > reach then
    offset = math2d.position.multiply_scalar(offset, reach / distance)
  end
  entity.teleport(math2d.position.add(entity.position, offset) --[[@as MapPosition]])
end

-- A dark tunnel scares a squirrel, so its visit ends in front of an underground belt, at the next update. A
-- thief grabs once more.
---@param record SquirrelRecord
---@param tick integer
local function end_visit(record, tick)
  record.blocking_until_tick = tick
  record.action_due_tick = tick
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
  if not belt_entity then
    clear_belt_ride(record)
    return false
  end

  -- A circuit condition can stop a belt. Then the squirrel stays where it is, like the items.
  local is_stopped = belt_entity.status == defines.entity_status.disabled_by_control_behavior
  local ticks = is_stopped and 0 or math.max(0, tick - ride.last_tick)
  local speed = belt_entity.prototype.belt_speed --[[@as number]]
  local line = belt_entity.get_transport_line(ride.line_index --[[@as defines.transport_line]])
  ride.remaining = ride.remaining - ticks * speed
  while ride.remaining < constants.squirrel_belt_ride_edge_distance do
    local following = next_line(line)
    if following and following.owner.type == "underground-belt" then
      end_visit(record, tick)
      following = nil
    end
    if not following then
      ride.remaining = constants.squirrel_belt_ride_edge_distance
      break
    end
    if ride.remaining >= 0 then
      break
    end

    local ticks_left = -ride.remaining / speed
    enter_line(record, ride, line, following)
    line = following
    belt_entity = line.owner
    speed = belt_entity.prototype.belt_speed --[[@as number]]
    ride.remaining = ride.remaining - ticks_left * speed
  end

  ride.last_tick = tick
  entity.direction = belt_entity.direction
  entity.orientation = render_ops.direction_to_orientation(belt_entity.direction)
  glide_to(entity, line.get_line_item_position(ride.remaining), ticks * speed * constants.squirrel_belt_ride_catch_up)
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
---@param update_pose (fun(record: SquirrelRecord, entity: LuaEntity, tick: integer))?
local function advance_active_belt_riders(tick, update_pose)
  for squirrel_id in pairs(storage_ops.get_active_belt_riders()) do
    local record, entity = storage_ops.find_squirrel(squirrel_id)

    if
      record
      and entity
      and record.mode == "blocking"
      and record.target
      and record.target.target_type == "belt"
      and record.belt_ride
    then
      if advance_belt_ride(record, entity, tick) and update_pose then
        update_pose(record, entity, tick)
      end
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
  forget_unused_belt_blocks = forget_unused_belt_blocks,
  convert_old_rides = convert_old_rides
}
