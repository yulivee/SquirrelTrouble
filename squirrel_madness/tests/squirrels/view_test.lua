-- Behavioral tests for scripts/squirrels/view.lua. A squirrel is spawned in a
-- small forest and read through the public squirrel snapshot and selection
-- overlay state of the squirrels package.

local constants = require("scripts.constants")
local modes = require("scripts.squirrels.modes")
local regions = require("scripts.regions.module")
local scene = require("tests.scene")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 2800, y = 2600}
local surface = scene.surface

local VALID_STATES = {
  calm = true,
  curious = true,
  mischievous = true,
  agitated = true,
  grieving = true
}

local function spawn_squirrel_in_forest()
  scene.spawn_forest(18, ORIGIN)

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(entity)
  ---@cast entity -?
  return squirrel_id, entity
end

describe("squirrels.view", function()
  before_each(function()
    scene.set_up(ORIGIN)
  end)
  after_each(scene.tear_down)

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

  it("reports sitting away from a belt without reporting a belt pose", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    modes.enter_idle(storage.squirrels[squirrel_id], entity, game.tick)

    local snapshot = squirrels.snapshot(squirrel_id)
    assert.equal(constants.names.squirrel_sitting, snapshot.entity_name)
    assert.is_false(snapshot.belt_riding)
    assert.is_false(snapshot.belt_pose_render)
  end)

  it("returns no snapshot for a squirrel that is gone but still has a record", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    entity.destroy()
    assert.is_not_nil(storage.squirrels[squirrel_id])

    assert.is_nil(squirrels.snapshot(squirrel_id))
  end)

  it("returns no overlay state and no snapshot for things that are not squirrels", function()
    local tree = surface().create_entity({name = "tree-01", position = ORIGIN})

    assert.is_nil(squirrels.selection_overlay_state(tree, game.tick))
    assert.is_nil(squirrels.snapshot(-1))
  end)
end)
