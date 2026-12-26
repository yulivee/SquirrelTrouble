-- Behavioral tests for scripts/debug/module.lua. Squirrels in a small forest are
-- spawned, inspected, and removed through the debug remote. It has no player as
-- the cause of a squirrel's death.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3000, y = 2800}
local spawned_entities ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

---@param origin MapPosition
---@param radius number
---@return Area
local function square_area(origin, radius)
  return {
    left_top = {x = origin.x - radius, y = origin.y - radius},
    right_bottom = {x = origin.x + radius, y = origin.y + radius}
  }
end

local function clear_origin()
  for _, entity in ipairs(surface().find_entities_filtered({area = square_area(ORIGIN, 48)})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

local function reset_storage()
  storage.regions = {}
  storage.squirrel_incidents = {}
  storage.next_squirrel_incident_id = 1
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_region_activity = {}
end

local function spawn_squirrel_in_forest()
  for index = 1, 18 do
    spawned_entities[#spawned_entities + 1] = surface().create_entity({
      name = "tree-01",
      position = {
        x = ORIGIN.x + (((index - 1) % 6) * 4),
        y = ORIGIN.y + (math.floor((index - 1) / 6) * 4)
      }
    })
  end

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(entity)
  return squirrel_id, entity
end

---@param position MapPosition
---@return RegionReport
local function fresh_region_report(position)
  return regions.get_region_report_at_position(surface(), position, {fresh = true})
end

---@param position MapPosition
---@return SquirrelState
local function squirrel_state_at(position)
  return remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, position.x, position.y) --[[@as SquirrelState]]
end

describe("debug remote", function()
  before_each(function()
    spawned_entities = {}
    reset_storage()
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
    clear_origin()
  end)

  after_each(function()
    for _, entity in ipairs(spawned_entities) do
      if entity.valid then
        entity.destroy()
      end
    end

    clear_origin()
    reset_storage()
  end)

  it("counts one squirrel death, starts grief and records no incident when the debug remote kills a squirrel", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    local position = entity.position
    assert.equal(0, fresh_region_report(position).recent_squirrel_deaths)
    assert.are_not.equal("grieving", squirrel_state_at(position))

    assert.is_true(remote.call(constants.mod_name, "debug_kill_squirrel", squirrel_id))

    assert.is_nil(squirrels.entity_for_squirrel_id(squirrel_id))
    assert.equal(1, fresh_region_report(position).recent_squirrel_deaths)
    assert.equal("grieving", squirrel_state_at(position))
    assert.equal(0, #remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index))
  end)

  it("exposes remote/debug inspection for squirrel state and local nuisance actions", function()
    local squirrel_id = spawn_squirrel_in_forest()
    local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_number(squirrel_id)
    assert.equal(1, #report.squirrels)
    assert.equal(squirrel_id, report.squirrels[1].squirrel_id)
    assert.is_string(report.squirrels[1].state)
    assert.is_string(report.squirrels[1].mode)
    assert.is_table(report.squirrels[1].position)
  end)

  it("can clear all squirrels on a surface in one debug call", function()
    spawn_squirrel_in_forest()
    remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, ORIGIN.x + 10, ORIGIN.y)

    local before = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)
    local destroyed = remote.call(constants.mod_name, "debug_clear_surface_squirrels", surface().index)
    local after = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index)

    assert.is_true(#before.squirrels >= 2)
    assert.equal(#before.squirrels, destroyed)
    assert.equal(0, #after.squirrels)
  end)
end)
