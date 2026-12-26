-- A small field with grass and nothing else, where the squirrel tests put belts, chests, and feeders
-- around one center. No forest and no player are near, so nothing happens there on its own.

local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local storage_ops = require("scripts.squirrels.storage")

local M = {}

M.CENTER = {x = 5400.5, y = 5200.5}
M.TICK = 100000

local RADIUS = 10
local surface = scene.surface

---@param dx number
---@param dy number
---@return MapPosition.struct
local function at(dx, dy)
  return {x = M.CENTER.x + dx, y = M.CENTER.y + dy}
end

local function clear_field()
  for _, entity in ipairs(surface().find_entities({at(-RADIUS, -RADIUS), at(RADIUS, RADIUS)})) do
    entity.destroy()
  end
end

function M.set_up()
  scene.reset_storage()
  surface().request_to_generate_chunks(M.CENTER, 1)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for dx = -RADIUS, RADIUS do
    for dy = -RADIUS, RADIUS do
      tiles[#tiles + 1] = {name = "grass-1", position = at(dx, dy)}
    end
  end
  surface().set_tiles(tiles, true)
  clear_field()
end

function M.tear_down()
  clear_field()
  scene.reset_storage()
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

M.surface = surface
M.at = at

return M
