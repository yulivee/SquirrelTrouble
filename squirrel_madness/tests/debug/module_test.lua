-- Behavioral tests for scripts/debug/module.lua. A squirrel is spawned in a
-- small forest and killed through the debug remote, which has no player as the
-- cause.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3000, y = 2800}
local spawned_entities ---@type LuaEntity[]

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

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

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y)
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(entity)
  return squirrel_id, entity
end

local function fresh_region_report(position)
  return regions.get_region_report_at_position(surface(), position, {fresh = true})
end

local function squirrel_state_at(position)
  return remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, position.x, position.y)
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
end)
