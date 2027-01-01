-- The placeholder: a hidden, invisible item on a belt. It lies under a squirrel that sits there, so nothing else
-- fits into its place, and the game moves it like any other item.

local constants = require("scripts.constants")
local position_util = require("scripts.util.position")
local target_ops = require("scripts.squirrels.target")

-- An item can go to a belt beside the last one within one tick. Splitters are two tiles wide.
local SEARCH_RADIUS = 1.5
-- Farther than a long-handed inserter reaches.
local INSERTER_SEARCH_RADIUS = 4

-- Finds the first item on the line that is accepted.
---@param line LuaTransportLine
---@param accept fun(item: DetailedItemOnLine): boolean
---@return DetailedItemOnLine?
local function find_item_on_line(line, accept)
  for _, item in ipairs(line.get_detailed_contents()) do
    if accept(item) then
      return item
    end
  end
end

---@param id integer
---@return fun(item: DetailedItemOnLine): boolean
local function has_id(id)
  return function(item)
    return item.unique_id == id
  end
end

---@param line LuaTransportLine
---@param id integer
---@return DetailedItemOnLine?
local function find_on_line(line, id)
  return find_item_on_line(line, has_id(id))
end

-- Finds the first item near the position that is accepted.
---@param surface LuaSurface
---@param position MapPosition
---@param accept fun(item: DetailedItemOnLine): boolean
---@return LuaTransportLine?
---@return DetailedItemOnLine?
local function find_item_near(surface, position, accept)
  for _, belt in ipairs(surface.find_entities_filtered({
    area = position_util.square_around(position, SEARCH_RADIUS),
    type = target_ops.BELT_TYPE_LIST
  })) do
    for line_index = 1, belt.get_max_transport_line_index() --[[@as integer]] do
      local line = belt.get_transport_line(line_index --[[@as defines.transport_line]])
      local item = find_item_on_line(line, accept)
      if item then
        return line, item
      end
    end
  end
end

-- Finds the placeholder near the place where it was one tick ago.
---@param surface LuaSurface
---@param position MapPosition
---@param id integer
---@return LuaTransportLine?
---@return DetailedItemOnLine?
local function find_near(surface, position, id)
  return find_item_near(surface, position, has_id(id))
end

-- Puts a placeholder at this distance to the end of the line, also when other items have moved up in the meantime.
-- The game can move it a little to where it fits, even onto the belt before or after.
---@param line LuaTransportLine
---@param remaining number
---@return LuaTransportLine? line
---@return DetailedItemOnLine? item
local function put(line, remaining)
  local surface = line.owner.surface
  local position = line.get_line_item_position(remaining)
  local others = {} ---@type table<integer, true>
  find_item_near(surface, position, function(item)
    others[item.unique_id] = true
    return false
  end)

  local stack = {name = constants.names.belt_placeholder, count = 1}
  if not line.insert_at(remaining, stack) then
    line.force_insert_at(remaining, stack)
  end
  return find_item_near(surface, position, function(item)
    return not others[item.unique_id]
  end)
end

---@param inventory LuaInventory? can also have no slots, for example after a ghost was mined
local function remove_from_inventory(inventory)
  local count = inventory and inventory.get_item_count(constants.names.belt_placeholder) or 0
  if inventory and count > 0 then
    inventory.remove({name = constants.names.belt_placeholder, count = count})
  end
end

-- An inserter or a player can pick up the placeholder like any other item. They must not keep it.
---@param surface LuaSurface
---@param position MapPosition
local function take_back(surface, position)
  for _, inserter in ipairs(surface.find_entities_filtered({
    type = "inserter",
    position = position,
    radius = INSERTER_SEARCH_RADIUS
  })) do
    local hand = inserter.held_stack
    if hand.valid_for_read and hand.name == constants.names.belt_placeholder then
      hand.clear()
    end
  end

  for _, player in pairs(game.connected_players) do
    remove_from_inventory(player.get_main_inventory())
  end
end

-- Takes the placeholder off the belt. The given items then lie exactly in its place, also on a full belt.
---@param surface LuaSurface
---@param position MapPosition where it was one tick ago
---@param id integer
---@param items CarriedItems?
---@return boolean has_put_items
local function remove(surface, position, id, items)
  local _, placeholder = find_near(surface, position, id)
  if not placeholder then
    take_back(surface, position)
    return false
  end

  if items then
    return placeholder.stack.set_stack(items)
  end
  placeholder.stack.clear()
  return false
end

return {
  find_on_line = find_on_line,
  find_near = find_near,
  put = put,
  take_back = take_back,
  remove = remove,
  remove_from_inventory = remove_from_inventory
}
