-- Behavioral tests for scripts/util/player_places.lua. The real player is moved
-- and switched to remote view on a second surface.

local player_places = require("scripts.util.player_places")

local ENGINEER = {x = -5200, y = -5200}
local VIEW = {x = -5100, y = -5250}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("util.player_places submodule", function()
  local player, start_position, start_surface, other_surface ---@type LuaPlayer, MapPosition, LuaSurface, LuaSurface

  before_each(function()
    player = game.players[1]
    start_position = player.physical_position
    start_surface = player.physical_surface
    other_surface = game.create_surface("player-places-test-" .. game.tick)
    player.teleport(ENGINEER, surface())
  end)

  after_each(function()
    player.exit_remote_view()
    player.teleport(start_position, start_surface)
    game.delete_surface(other_surface)
  end)

  it("returns only the place of the engineer outside remote view", function()
    local places = player_places.active()

    assert.equal(1, #places)
    assert.equal(player.index, places[1].key)
    assert.equal(surface().index, places[1].surface.index)
    assert.are.same(ENGINEER, places[1].position)
  end)

  it("adds the place of the map view in remote view", function()
    player.set_controller({type = defines.controllers.remote, surface = other_surface, position = VIEW})

    local places = player_places.active()

    assert.equal(2, #places)
    assert.equal(player.index, places[1].key)
    assert.equal(surface().index, places[1].surface.index)
    assert.are.same(ENGINEER, places[1].position)
    assert.equal(player.index .. ":view", places[2].key)
    assert.equal(other_surface.index, places[2].surface.index)
    assert.are.same(VIEW, places[2].position)
  end)
end)
