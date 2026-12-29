-- A small field with grass and nothing else, where the squirrel tests put belts, chests, and feeders
-- around one center. No forest and no player are near, so nothing happens there on its own.

local belt_theft = require("scripts.squirrels.belt_theft")
local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local regions = require("scripts.regions.module")
local scene = require("tests.scene")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

local M = {}

M.CENTER = {x = 5400.5, y = 5200.5}
M.TICK = 100000

local surface = scene.surface

---@param dx number
---@param dy number
---@return MapPosition.struct
local function at(dx, dy)
  return {x = M.CENTER.x + dx, y = M.CENTER.y + dy}
end

function M.set_up()
  scene.set_up(M.CENTER)
end

---@param pressure number
function M.set_habitat_pressure(pressure)
  local coord = regions.position_to_region_coord(M.CENTER)
  storage.regions[surface().index] = {
    [storage_ops.region_key(coord.x, coord.y)] = {habitat_pressure = pressure}
  }
end

-- A region report with only the field that the squirrels read.
---@param pressure number
---@return RegionReport
function M.report(pressure)
  return {habitat_pressure = pressure} --[[@as RegionReport]]
end

---@param name string
---@param position MapPosition?
---@return LuaEntity
function M.place(name, position)
  local entity = surface().create_entity({name = name, position = position or M.CENTER, force = "player"})
  assert.is_not_nil(entity)
  return entity --[[@as LuaEntity]]
end

---@param name string
---@param item_name string
---@param count integer
---@param position MapPosition?
---@return LuaEntity
---@return LuaInventory
function M.place_filled(name, item_name, count, position)
  local container = M.place(name, position)
  local inventory = container.get_inventory(defines.inventory.chest) --[[@as LuaInventory]]
  assert.equal(count, inventory.insert({name = item_name, count = count}))
  return container, inventory
end

-- Only for calls inside a test: a squirrel from before_each could walk before the test starts.
---@param position MapPosition
---@param home_position MapPosition
---@return SquirrelRecord
function M.spawn_squirrel(position, home_position)
  local coord = regions.position_to_region_coord(M.CENTER)
  local squirrel = surface().create_entity({name = constants.names.squirrel, position = position, force = "neutral"})
  assert.is_not_nil(squirrel)
  return record_ops.create_record(squirrel, home_position, coord.x, coord.y, M.TICK - 1000) --[[@as SquirrelRecord]]
end

---@param position MapPosition
---@param direction defines.direction
---@return LuaEntity
local function place_belt(position, direction)
  return surface().create_entity({
    name = "transport-belt", position = position, direction = direction, force = "player"
  }) --[[@as LuaEntity]]
end

-- A row of belts to the east. The first one lies in the center.
---@param length integer
---@return LuaEntity[]
function M.place_belts(length)
  local belts = {} ---@type LuaEntity[]
  for index = 1, length do
    belts[index] = place_belt(at(index - 1, 0), defines.direction.east)
  end
  return belts
end

-- Four belts that lead into each other, so nothing on them ever gets to an end.
---@return LuaEntity[]
function M.place_belt_ring()
  return {
    place_belt(at(0, 0), defines.direction.east),
    place_belt(at(1, 0), defines.direction.south),
    place_belt(at(1, 1), defines.direction.west),
    place_belt(at(0, 1), defines.direction.north)
  }
end

-- Fills every place. The items at the end of the last belt cannot move, so the whole row stands still.
---@param belts LuaEntity[]
---@param left string
---@param right string
function M.pack_belts(belts, left, right)
  for _, belt in ipairs(belts) do
    for line_index, name in ipairs({left, right}) do
      for place = 0, 3 do
        assert.is_true(belt.get_transport_line(line_index --[[@as defines.transport_line]]).insert_at(place * 0.25, {name = name, count = 1}))
      end
    end
  end
end

-- A squirrel that has just sat down on the belt.
---@param belt LuaEntity?
---@param intent SquirrelIntent
---@param item_name string?
---@param line_index integer?
---@return SquirrelRecord
function M.sit_down(belt, intent, item_name, line_index)
  ---@cast belt -?
  local record = M.spawn_squirrel(at(0, 3), at(-6, 0))
  record.intent = intent
  record.last_action_tick = -100000
  record.target = target_ops.serialize_target(belt, "belt", item_name, 1)
  record.target.line_index = line_index or 1
  belt_theft.start_belt_block(record, record.entity, belt, game.tick)
  return record
end

M.tear_down = scene.tear_down
M.surface = surface
M.at = at

return M
