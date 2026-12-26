-- Behavioral tests for scripts/squirrels/modes.lua.

local constants = require("scripts.constants")
local scene = require("tests.squirrels.scene")

local BELT_ORIGIN = scene.BELT_ORIGIN
local surface = scene.surface

describe("squirrels.modes in the game loop", function()
  local player_position
  local last_cleanup_tick

  before_each(function()
    scene.set_up()
    player_position = game.players[1].position
    last_cleanup_tick = storage.squirrel_last_cleanup_tick
  end)

  after_each(function()
    scene.tear_down()
    game.players[1].teleport(player_position, surface())
    storage.squirrel_last_cleanup_tick = last_cleanup_tick
  end)

  it("lets calm squirrels linger in idle mode for longer stretches", function()
    scene.spawn_forest(18, BELT_ORIGIN)
    game.players[1].teleport(BELT_ORIGIN, surface())
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y + 6)

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_move_timeout + (constants.squirrel_update_interval * 2)
    )

    local before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(before)
    assert.equal("idle", before.mode)

    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", 60 * 6)

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(after)
    assert.equal("idle", after.mode)
  end)
end)
