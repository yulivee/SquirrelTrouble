-- Behavioral tests for scripts/squirrels/movement.lua. Sends a real squirrel
-- somewhere or stops it, and reads the command back from the game.

local constants = require("scripts.constants")
local field = require("tests.squirrels.field")
local movement = require("scripts.squirrels.movement")

local START = {x = 5400.5, y = 5200.5}
local DESTINATION = {x = 5406.5, y = 5197.5}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("squirrels.movement submodule", function()
  local squirrel ---@type LuaEntity?
  local chest

  before_each(function()
    surface().request_to_generate_chunks(START, 1)
    surface().force_generate_chunk_requests()

    squirrel = surface().create_entity({name = constants.names.squirrel, position = START, force = "neutral"})
    assert.is_not_nil(squirrel)
  end)

  after_each(function()
    if squirrel and squirrel.valid then
      squirrel.destroy()
    end
    if chest and chest.valid then
      chest.destroy()
    end
    squirrel, chest = nil, nil
  end)

  local function new_chest()
    chest = surface().create_entity({name = "wooden-chest", position = START, force = "neutral"})
    assert.is_not_nil(chest)
    return chest
  end

  it("sends a squirrel to the destination", function()
    assert.is_true(movement.move_entity(squirrel, DESTINATION))

    local command = squirrel.commandable.command
    assert.equal(defines.command.go_to_location, command.type)
    assert.equal(DESTINATION.x, command.destination.x)
    assert.equal(DESTINATION.y, command.destination.y)
  end)

  it("lets a squirrel walk up to less than one tile from the destination", function()
    movement.move_entity(squirrel, DESTINATION)

    -- Without a radius, the game lets a unit stop 3 tiles away.
    assert.is_true(squirrel.commandable.command.radius < 1)
  end)

  it("lets no enemy distract a walking squirrel", function()
    movement.move_entity(squirrel, DESTINATION)

    assert.equal(defines.distraction.none, squirrel.commandable.command.distraction)
  end)

  it("stops a walking squirrel", function()
    movement.move_entity(squirrel, DESTINATION)

    movement.stop_entity(squirrel)

    assert.equal(defines.command.stop, squirrel.commandable.command.type)
  end)

  it("lets no enemy distract a stopped squirrel", function()
    movement.stop_entity(squirrel)

    assert.equal(defines.distraction.none, squirrel.commandable.command.distraction)
  end)

  it("reports that a missing or removed squirrel does not move", function()
    squirrel.destroy()

    assert.is_false(movement.move_entity(nil, DESTINATION))
    assert.is_false(movement.move_entity(squirrel, DESTINATION))
  end)

  it("ignores a stop for a missing or removed squirrel", function()
    squirrel.destroy()

    assert.is_true((pcall(movement.stop_entity, nil)))
    assert.is_true((pcall(movement.stop_entity, squirrel)))
  end)

  it("raises an error that names the entity when it cannot move", function()
    local ok, message = pcall(movement.move_entity, new_chest(), DESTINATION)

    assert.is_false(ok)
    assert.is_not_nil(tostring(message):find("'wooden-chest' to be commandable", 1, true))
  end)

  it("raises an error that names the entity when it cannot be stopped", function()
    local ok, message = pcall(movement.stop_entity, new_chest())

    assert.is_false(ok)
    assert.is_not_nil(tostring(message):find("'wooden-chest' to be commandable", 1, true))
  end)
end)

describe("squirrels.movement in the game", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  ---@param from MapPosition
  ---@param to MapPosition
  ---@return number
  local function distance(from, to)
    return math.sqrt((to.x - from.x) ^ 2 + (to.y - from.y) ^ 2)
  end

  -- When the grid for the path search is too coarse, a squirrel first walks to a far grid point.
  for name, direction in pairs({east = {1, 0}, west = {-1, 0}, south = {0, 1}, north = {0, -1}}) do
    it("walks straight to a near destination in the " .. name, function()
      async(120)
      local start = field.at(direction[1] * 2, direction[2] * 2)
      local destination = field.at(direction[1] * 5.5, direction[2] * 5.5)
      local squirrel = field.surface().create_entity({name = constants.names.squirrel, position = start, force = "neutral"})
      assert.is_not_nil(squirrel)
      local nearest = distance(start, destination)
      movement.move_entity(squirrel, destination)

      on_tick(function()
        local left = distance(squirrel.position, destination)
        assert.is_true(left < nearest + 0.2, "the squirrel walks away from its destination")
        nearest = math.min(nearest, left)
        if nearest < 1 then
          done()
        end
      end)
    end)
  end
end)
