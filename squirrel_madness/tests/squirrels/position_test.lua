-- Behavioral tests for scripts/squirrels/position.lua. The distance checks use
-- the real player, who is moved and switched to remote view.

local position_ops = require("scripts.squirrels.position")

local ENGINEER = {x = -5200, y = -5200}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("squirrels.position submodule", function()
  it("copies a position, so that later changes to the original do not reach the copy", function()
    local original = {x = -5200.5, y = 17.25}

    local copy = position_ops.clone(original)
    original.x = 0
    original.y = 0

    assert.are.same({x = -5200.5, y = 17.25}, copy)
  end)

  it("gives positions within the same tenth of a tile the same key", function()
    assert.equal("12:-35", position_ops.round_key({x = 1.2, y = -3.5}))
    assert.equal("12:-35", position_ops.round_key({x = 1.16, y = -3.54}))
    assert.equal("12:-35", position_ops.round_key({x = 1.24, y = -3.46}))
    assert.equal("13:-34", position_ops.round_key({x = 1.26, y = -3.44}))
  end)

  it("moves a position by a distance along an angle", function()
    local east = position_ops.with_offset({x = 10, y = 20}, 0, 4)
    assert.near(14, east.x, 0.0001)
    assert.near(20, east.y, 0.0001)

    local south = position_ops.with_offset({x = 10, y = 20}, math.pi / 2, 4)
    assert.near(10, south.x, 0.0001)
    assert.near(24, south.y, 0.0001)

    local diagonal = position_ops.with_offset({x = 10, y = 20}, math.pi / 6, 4)
    assert.near(13.4641, diagonal.x, 0.0001)
    assert.near(22, diagonal.y, 0.0001)
  end)

  it("counts a position as reached within 1.4 tiles", function()
    local squirrel = ({position = {x = 0, y = 0}}) --[[@as LuaEntity]]

    assert.is_true(position_ops.reached_position(squirrel, {x = 0, y = 0}))
    assert.is_true(position_ops.reached_position(squirrel, {x = 1.39, y = 0}))
    assert.is_false(position_ops.reached_position(squirrel, {x = 0, y = 1.41}))
  end)

  it("counts a position as reached up to and including a given distance", function()
    local squirrel = ({position = {x = 0, y = 0}}) --[[@as LuaEntity]]

    assert.is_true(position_ops.reached_position(squirrel, {x = 3, y = 4}, 5))
    assert.is_false(position_ops.reached_position(squirrel, {x = 3, y = 4.1}, 5))
    assert.is_false(position_ops.reached_position(squirrel, {x = 1, y = 0}, 0.5))
  end)

  describe("near players", function()
    local player, start_position, start_surface, other_surface ---@type LuaPlayer, MapPosition, LuaSurface, LuaSurface

    ---@param view_surface LuaSurface
    ---@param position MapPosition
    local function view_from(view_surface, position)
      player.set_controller({type = defines.controllers.remote, surface = view_surface, position = position})
    end

    before_each(function()
      player = game.players[1]
      start_position = player.physical_position
      start_surface = player.physical_surface
      other_surface = game.create_surface("squirrel-position-test-" .. game.tick)
      player.teleport(ENGINEER, surface())
    end)

    after_each(function()
      player.exit_remote_view()
      player.teleport(start_position, start_surface)
      game.delete_surface(other_surface)
    end)

    it("measures the squared distance to the nearer of the engineer and the map view", function()
      view_from(surface(), {x = -5180, y = -5200})

      -- 3 and 4 tiles from the engineer, then 3 and 4 tiles from the map view
      assert.equal(25, position_ops.nearest_player_distance_squared(surface().index, {x = -5197, y = -5196}))
      assert.equal(25, position_ops.nearest_player_distance_squared(surface().index, {x = -5183, y = -5196}))
    end)

    it("measures only to places on the same surface", function()
      assert.is_nil(position_ops.nearest_player_distance_squared(other_surface.index, ENGINEER))

      view_from(other_surface, {x = -5190, y = -5200})

      assert.equal(100, position_ops.nearest_player_distance_squared(surface().index, {x = -5190, y = -5200}))
      assert.equal(0, position_ops.nearest_player_distance_squared(other_surface.index, {x = -5190, y = -5200}))
    end)

    it("returns the position of the engineer, not of the map view", function()
      view_from(other_surface, {x = -5190, y = -5200})

      assert.are.same(ENGINEER, position_ops.player_position_for_index(surface().index, player.index))
      assert.is_nil(position_ops.player_position_for_index(other_surface.index, player.index))
    end)

    it("returns no position on the surface that the engineer has left", function()
      player.teleport(ENGINEER, other_surface)

      assert.is_nil(position_ops.player_position_for_index(surface().index, player.index))
      assert.are.same(ENGINEER, position_ops.player_position_for_index(other_surface.index, player.index))
    end)

    it("returns no position without a player", function()
      assert.is_nil(position_ops.player_position_for_index(surface().index, nil))
      assert.is_nil(position_ops.player_position_for_index(surface().index, 4711))
    end)

    it("accepts a position at the minimum distance from the player and rejects a closer one", function()
      ---@param x number
      ---@return boolean
      local function respects_buffer(x)
        return position_ops.position_respects_player_buffer(surface().index, {x = x, y = -5200}, 12)
      end

      assert.is_true(respects_buffer(-5180))
      assert.is_true(respects_buffer(-5188))
      assert.is_false(respects_buffer(-5188.5))
      assert.is_false(respects_buffer(-5200))
    end)

    it("accepts every position without a minimum distance or without a player on the surface", function()
      assert.is_true(position_ops.position_respects_player_buffer(surface().index, ENGINEER, nil))
      assert.is_true(position_ops.position_respects_player_buffer(other_surface.index, ENGINEER, 12))
    end)
  end)
end)
