local constants = require("scripts.constants")
local math2d = require("math2d")
local carrying_ops = require("scripts.squirrels.carrying")
local placeholder_ops = require("scripts.squirrels.placeholder")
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

-- How far the place lies beside the line.
---@param line LuaTransportLine
---@param place MapPosition
---@return number
local function distance_to_line(line, place)
  local front = line.get_line_item_position(0)
  local along = math2d.position.subtract(line.get_line_item_position(line.line_length), front)
  local entry = math2d.position.subtract(place, front)
  local share = (entry.x * along.x + entry.y * along.y) / (along.x * along.x + along.y * along.y)
  local remaining = line.line_length * math.max(0, math.min(1, share))
  return math2d.position.distance(place, line.get_line_item_position(remaining))
end

-- Whether a squirrel can ride on from the end of the line. A dark tunnel scares it.
-- LuaTransportLine::output_lines does not help: it is empty as soon as the game has joined the lines of
-- several belts, about 90 ticks after they were built.
---@param line LuaTransportLine
---@return boolean
local function leads_on(line)
  local belt_entity = line.owner
  if belt_entity.type == "splitter" and line.index <= lines_at_back(belt_entity) then
    return true
  end

  local place = line.get_line_item_position(0)
  local nearest_type ---@type string?
  local nearest_distance = math.huge
  for _, next_belt in ipairs(belt_entity.belt_neighbours.outputs) do
    if target_ops.BELT_TYPES[next_belt.type] then
      for line_index = 1, lines_at_back(next_belt) do
        local distance = distance_to_line(next_belt.get_transport_line(line_index --[[@as defines.transport_line]]), place)
        if distance < nearest_distance then
          nearest_type, nearest_distance = next_belt.type, distance
        end
      end
    end
  end

  return nearest_type ~= nil and nearest_type ~= "underground-belt"
end

-- Whether a squirrel at this distance to the end of the line must hop off now: at the end of the belts, or because
-- robots come to mine the belt. They first carry its items away, and would take the placeholder again and again.
---@param line LuaTransportLine
---@param remaining number
---@return boolean
local function must_hop_off(line, remaining)
  if line.owner.to_be_deconstructed() then
    return true
  end

  -- On a very fast belt, the squirrel would be behind the end in the next tick.
  local speed = line.owner.prototype.belt_speed --[[@as number]]
  return remaining < math.max(constants.squirrel_belt_ride_edge_distance, speed) and not leads_on(line)
end

-- The space of one item on a belt, where a squirrel can sit.
---@class BeltPlace
---@field line LuaTransportLine
---@field remaining number the distance to the end of the line
---@field stack LuaItemStack? the item that lies there

-- The lines of a belt where a squirrel can sit, and first the given one. It does not sit in a tunnel.
---@param belt_entity LuaEntity
---@param first_index integer
---@return LuaTransportLine[]
local function lines_to_sit_on(belt_entity, first_index)
  local count = belt_entity.type == "splitter" and 8 or 2
  local lines = {} ---@type LuaTransportLine[]
  for offset = 0, count - 1 do
    local line_index = (first_index - 1 + offset) % count + 1
    lines[#lines + 1] = belt_entity.get_transport_line(line_index --[[@as defines.transport_line]])
  end
  return lines
end

-- The free place that is the farthest from the end of the belt, so that the ride is long.
---@param belt_entity LuaEntity
---@param first_index integer
---@return BeltPlace?
local function free_place(belt_entity, first_index)
  for _, line in ipairs(lines_to_sit_on(belt_entity, first_index)) do
    local remaining = line.line_length - constants.squirrel_belt_ride_edge_distance
    -- At the end of a line, the game could put the placeholder onto the next belt.
    while remaining >= constants.squirrel_belt_ride_edge_distance do
      if line.can_insert_at(remaining) then
        return {line = line, remaining = remaining}
      end
      remaining = remaining - constants.squirrel_belt_place_search_step
    end
  end
end

-- The place of the item that is the farthest from the end of the belt.
---@param belt_entity LuaEntity
---@param first_index integer
---@param is_wanted fun(stack: LuaItemStack): boolean
---@return BeltPlace?
local function item_place(belt_entity, first_index, is_wanted)
  for _, line in ipairs(lines_to_sit_on(belt_entity, first_index)) do
    local place ---@type BeltPlace?
    for _, item in ipairs(line.get_detailed_contents()) do
      -- Another squirrel sits on a placeholder.
      if
        item.stack.name ~= constants.names.belt_placeholder
        and is_wanted(item.stack)
        and (not place or item.position > place.remaining)
      then
        place = {line = line, remaining = item.position, stack = item.stack}
      end
    end
    if place then
      return place
    end
  end
end

---@class BeltRide
---@field belt SquirrelTarget the belt under the squirrel
---@field line_index integer the transport line of this belt that carries the squirrel
---@field remaining number the distance to the end of this line
---@field position MapPosition.struct the place of the squirrel on this line
---@field placeholder_id integer? the item that blocks this place; nil when the squirrel blocks nothing
---@field item CarriedItems? the item that lay in this place; the squirrel puts it back when it leaves
---@field has_hopped_off true? the ride is over, and the visit ends at the next update

---@param record SquirrelRecord
---@param active boolean
local function set_record_belt_rider(record, active)
  storage_ops.get_active_belt_riders()[record.squirrel_id] = active or nil
end

-- Unblocks the place, and puts the item back that lay there. When the place is gone, the item drops beside it.
-- The squirrel stays where it is.
---@param record SquirrelRecord
---@param ride BeltRide
local function unblock_place(record, ride)
  local surface = game.surfaces[record.surface_index]
  local item = ride.item
  local is_back = surface
    and ride.placeholder_id
    and placeholder_ops.remove(surface, ride.position, ride.placeholder_id, item)
  if surface and item and not is_back then
    carrying_ops.drop_items(surface, ride.position, item)
  end

  ride.placeholder_id = nil
  ride.item = nil
  if item then
    render_ops.sync_render(record, target_ops.resolve_entity_reference(record.entity))
  end
end

---@param record SquirrelRecord?
local function clear_belt_ride(record)
  if not (record and record.belt_ride) then
    return
  end

  local ride = record.belt_ride ---@type BeltRide
  unblock_place(record, ride)
  record.belt_ride = nil
  set_record_belt_rider(record, false)
end

---@param record SquirrelRecord
---@param belt_entity LuaEntity
local function refresh_belt_target_from_ride(record, belt_entity)
  local current_target = record.target or {}
  record.target = target_ops.serialize_target(
    belt_entity,
    "belt",
    current_target.item_name,
    current_target.count or 1
  )
  record.target.line_index = current_target.line_index or 1
end

---@param ride BeltRide
---@param line LuaTransportLine
---@param remaining number
local function set_ride_place(ride, line, remaining)
  ride.line_index = line.index --[[@as integer]]
  ride.remaining = remaining
  ride.position = line.get_line_item_position(remaining) --[[@as MapPosition.struct]]
end

-- Older versions tried to stop the belt under a squirrel, and stored its ride in other ways. The squirrels of
-- such a save finish their visit without a ride.
local function end_old_rides()
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local belt_entity = record.belt_ride and target_ops.resolve_entity_reference(record.belt_ride.belt.entity)
    if belt_entity then
      belt_entity.disabled_by_script = false
    end
    record.belt_ride = nil
  end
  storage.squirrel_active_belt_riders = {}
end

-- The squirrel sits down at the place, which must be free now. It blocks nothing without a place, and where it must
-- hop off at once.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param belt_entity LuaEntity
---@param place BeltPlace?
---@param item_from_place CarriedItems? the item that the squirrel puts back when it leaves
local function begin_belt_ride(record, entity, belt_entity, place, item_from_place)
  clear_belt_ride(record)

  local line_index = record.target and record.target.line_index or 1
  local line = place and place.line or lines_to_sit_on(belt_entity, line_index)[1] --[[@as LuaTransportLine]]
  local remaining = place and place.remaining or line.line_length - constants.squirrel_belt_ride_edge_distance
  local item ---@type DetailedItemOnLine?
  local has_hopped_off = place ~= nil and must_hop_off(line, remaining)
  if place and not has_hopped_off then
    local line_of_item
    line_of_item, item = placeholder_ops.put(line, remaining)
    line = line_of_item or line
    remaining = item and item.position or remaining
  end

  local ride = ({
    belt = target_ops.serialize_target(line.owner, "belt", nil, 1),
    placeholder_id = item and item.unique_id,
    item = item_from_place,
    has_hopped_off = has_hopped_off or nil
  }) --[[@as BeltRide]]
  set_ride_place(ride, line, remaining)
  record.belt_ride = ride
  set_record_belt_rider(record, true)
  entity.teleport(ride.position)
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

-- Something took the placeholder, for example an inserter. The squirrel stays, and blocks its place again.
---@param record SquirrelRecord
---@param ride BeltRide
---@param surface LuaSurface
---@return LuaTransportLine? line nil when the belt is gone, or takes no placeholder
---@return number remaining
local function block_place_again(record, ride, surface)
  placeholder_ops.take_back(surface, ride.position)
  local belt_entity = target_ops.resolve_target_reference(record.surface_index, ride.belt)
  if not belt_entity then
    return nil, 0
  end

  local line, item = placeholder_ops.put(
    belt_entity.get_transport_line(ride.line_index --[[@as defines.transport_line]]),
    ride.remaining
  )
  if not (line and item) then
    return nil, 0
  end
  ride.placeholder_id = item.unique_id
  return line, item.position
end

---@param record SquirrelRecord
---@param ride BeltRide
---@param surface LuaSurface
---@return LuaTransportLine? line nil when the belt is gone, or takes no placeholder
---@return number remaining
local function find_place(record, ride, surface)
  local belt_entity = target_ops.resolve_entity_reference(ride.belt.entity)
  local line = belt_entity and belt_entity.get_transport_line(ride.line_index --[[@as defines.transport_line]])
  local item = line and placeholder_ops.find_on_line(line, ride.placeholder_id --[[@as integer]])
  if not item then
    line, item = placeholder_ops.find_near(surface, ride.position, ride.placeholder_id --[[@as integer]])
  end
  if item then
    return line, item.position
  end
  return block_place_again(record, ride, surface)
end

-- The squirrel follows its placeholder. Call it in every tick.
---@param record SquirrelRecord
---@param entity LuaEntity
---@param tick integer
local function advance_belt_ride(record, entity, tick)
  local ride = record.belt_ride
  if not ride then
    return
  end

  if not ride.placeholder_id then
    -- The belt also carries units, but this squirrel waits here for the end of its visit.
    entity.teleport(ride.position)
    return
  end

  local line, remaining = find_place(record, ride, entity.surface)
  if not line then
    clear_belt_ride(record)
    return
  end

  local belt_entity = line.owner
  set_ride_place(ride, line, remaining)
  if belt_entity ~= ride.belt.entity then
    ride.belt = target_ops.serialize_target(belt_entity, "belt", nil, 1) --[[@as SquirrelTarget]]
    refresh_belt_target_from_ride(record, belt_entity)
  end

  entity.direction = belt_entity.direction
  entity.orientation = render_ops.direction_to_orientation(belt_entity.direction)
  local speed = belt_entity.prototype.belt_speed --[[@as number]]
  glide_to(entity, ride.position, speed * constants.squirrel_belt_ride_catch_up)

  if must_hop_off(line, remaining) then
    -- The visit ends at the next update. A thief grabs once more.
    unblock_place(record, ride)
    ride.has_hopped_off = true
    record.action_due_tick = tick
  end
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
    local record, entity = storage_ops.find_squirrel(squirrel_id)

    if
      record
      and entity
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
  free_place = free_place,
  item_place = item_place,
  remove_belt_item = remove_belt_item,
  advance_active_belt_riders = advance_active_belt_riders,
  end_old_rides = end_old_rides
}
