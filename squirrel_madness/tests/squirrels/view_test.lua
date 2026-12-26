-- Behavioral tests for scripts/squirrels/view.lua. A squirrel is spawned in a
-- small forest and read through the public squirrel snapshot and selection
-- overlay state of the squirrels package.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 2800, y = 2600}
local spawned_entities ---@type LuaEntity[]

local VALID_STATES = {
  calm = true,
  curious = true,
  mischievous = true,
  agitated = true,
  grieving = true
}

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
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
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
  ---@cast entity -?
  return squirrel_id, entity
end

describe("squirrels.view", function()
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

  it("reads a spawned squirrel through the public snapshot", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    local coord = regions.position_to_region_coord(entity.position)

    local snapshot = squirrels.snapshot(squirrel_id)

    assert.is_not_nil(snapshot)
    assert.equal(squirrel_id, snapshot.squirrel_id)
    assert.equal(surface().index, snapshot.surface_index)
    assert.equal(coord.x, snapshot.region_x)
    assert.equal(coord.y, snapshot.region_y)
    assert.equal(constants.names.squirrel, snapshot.entity_name)
    assert.same({x = entity.position.x, y = entity.position.y}, snapshot.position)
    assert.is_not_nil(snapshot.home_position)
    assert.is_false(snapshot.belt_riding)
    assert.is_nil(snapshot.carrying)
  end)

  it("reads a spawned squirrel through the public selection overlay state", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    local snapshot = squirrels.snapshot(squirrel_id)

    local overlay = squirrels.selection_overlay_state(entity, game.tick)

    assert.is_not_nil(overlay)
    assert.equal(squirrel_id, overlay.squirrel_id)
    assert.is_true(VALID_STATES[overlay.state] == true)
    assert.equal(overlay.local_radius, overlay.radius)
    assert.is_true(overlay.radius > 0)
    assert.is_true(overlay.belt_interest_radius >= overlay.radius)
    assert.equal(snapshot.region_x, overlay.region_x)
    assert.equal(snapshot.region_y, overlay.region_y)
    assert.equal(snapshot.mode, overlay.mode)
    assert.same(snapshot.home_position, overlay.home_position)
  end)

  it("returns no overlay state and no snapshot for things that are not squirrels", function()
    local tree = surface().create_entity({name = "tree-01", position = ORIGIN})
    spawned_entities[#spawned_entities + 1] = tree

    assert.is_nil(squirrels.selection_overlay_state(tree, game.tick))
    assert.is_nil(squirrels.snapshot(-1))
  end)
end)
