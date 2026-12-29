-- Behavioral tests for scripts/squirrels/render.lua. Exercises the real render
-- logic against a live entity and real render objects so the ongoing
-- decomposition of the squirrel runtime cannot silently change rendering.

local constants = require("scripts.constants")
local render_ops = require("scripts.squirrels.render")
local scene = require("tests.scene")

local PLACE = {x = 210, y = 210}

describe("squirrels.render submodule", function()
  local target

  before_each(function()
    scene.set_up(PLACE)
    target = scene.surface().create_entity({
      name = "wooden-chest",
      position = PLACE,
      force = game.forces.player
    })
    assert.is_not_nil(target)
  end)

  after_each(scene.tear_down)

  it("maps cardinal directions to orientations", function()
    assert.equal(0, render_ops.direction_to_orientation(defines.direction.north))
    assert.equal(0.25, render_ops.direction_to_orientation(defines.direction.east))
    assert.equal(0.5, render_ops.direction_to_orientation(defines.direction.south))
    assert.equal(0.75, render_ops.direction_to_orientation(defines.direction.west))
  end)

  it("maps an orientation to the nearest of the 16 directions", function()
    assert.equal(defines.direction.north, render_ops.orientation_to_direction(0))
    assert.equal(defines.direction.northeast, render_ops.orientation_to_direction(0.125))
    assert.equal(defines.direction.west, render_ops.orientation_to_direction(0.75))
    assert.equal(defines.direction.east, render_ops.orientation_to_direction(0.22))
    assert.equal(defines.direction.east, render_ops.orientation_to_direction(0.28))
    assert.equal(defines.direction.north, render_ops.orientation_to_direction(0.99))
  end)

  it("draws a carried-item sprite and a count label", function()
    local record = ({carrying = {name = constants.names.nut, count = 6}}) --[[@as SquirrelRecord]]

    render_ops.sync_render(record, target)

    assert.is_not_nil(record.render_id)
    assert.is_not_nil(record.render_count_id)
  end)

  it("skips rendering when nothing is carried", function()
    local record = ({}) --[[@as SquirrelRecord]]

    render_ops.sync_render(record, target)

    assert.is_nil(record.render_id)
    assert.is_nil(record.render_count_id)
  end)

  it("destroys existing render objects and clears their handles", function()
    local record = ({carrying = {name = constants.names.nut, count = 6}}) --[[@as SquirrelRecord]]
    render_ops.sync_render(record, target)
    assert.is_not_nil(record.render_id)

    render_ops.destroy_render(record)

    assert.is_nil(record.render_id)
    assert.is_nil(record.render_count_id)
  end)
end)
