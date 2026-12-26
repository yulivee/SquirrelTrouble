-- Behavioral tests for scripts/squirrels/cooldowns.lua: how long squirrels leave a target alone,
-- and how long a squirrel and its region wait after a theft.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")

local TICK = 100000

describe("squirrels.cooldowns", function()
  local saved_activity
  local saved_cooldowns

  before_each(function()
    saved_activity = storage.squirrel_region_activity
    saved_cooldowns = storage.squirrel_target_cooldowns
    storage.squirrel_region_activity = {}
    storage.squirrel_target_cooldowns = {}
  end)

  after_each(function()
    storage.squirrel_region_activity = saved_activity
    storage.squirrel_target_cooldowns = saved_cooldowns
  end)

  ---@param region_x integer
  ---@return SquirrelRecord
  local function squirrel_in_region(region_x)
    return {surface_index = 1, region_x = region_x, region_y = 7, last_action_tick = 0} --[[@as SquirrelRecord]]
  end

  it("puts only the noted target on cooldown", function()
    local first = ({unit_number = 901}) --[[@as LuaEntity]]
    local second = ({unit_number = 902}) --[[@as LuaEntity]]
    cooldowns.note_target_cooldown(first, TICK)

    assert.is_true(cooldowns.target_is_on_cooldown(first, TICK + constants.squirrel_target_cooldown - 1))
    assert.is_false(cooldowns.target_is_on_cooldown(first, TICK + constants.squirrel_target_cooldown))
    assert.is_falsy(cooldowns.target_is_on_cooldown(second, TICK))
  end)

  it("forgets a target when its cooldown is over", function()
    cooldowns.note_target_cooldown(({unit_number = 901}) --[[@as LuaEntity]], TICK)
    cooldowns.note_target_cooldown(({unit_number = 902}) --[[@as LuaEntity]], TICK + 1)

    cooldowns.forget_expired_targets(TICK + constants.squirrel_target_cooldown)

    assert.same({["902"] = TICK + 1 + constants.squirrel_target_cooldown}, storage.squirrel_target_cooldowns)
  end)

  it("lets a squirrel steal again after its own cooldown", function()
    local thief = squirrel_in_region(3)
    assert.is_true(cooldowns.theft_is_available(thief, TICK))

    cooldowns.note_theft(thief, TICK)

    assert.is_false(cooldowns.theft_is_available(thief, TICK + constants.squirrel_action_cooldown - 1))
    assert.is_true(cooldowns.theft_is_available(thief, TICK + constants.squirrel_action_cooldown))
  end)

  it("lets the other squirrels of the region steal after the shorter region cooldown", function()
    cooldowns.note_theft(squirrel_in_region(3), TICK)
    local neighbour = squirrel_in_region(3)

    assert.is_false(cooldowns.theft_is_available(neighbour, TICK + constants.squirrel_region_action_cooldown - 1))
    assert.is_true(cooldowns.theft_is_available(neighbour, TICK + constants.squirrel_region_action_cooldown))
  end)

  it("does not make squirrels of other regions wait", function()
    cooldowns.note_theft(squirrel_in_region(3), TICK)

    assert.is_true(cooldowns.theft_is_available(squirrel_in_region(4), TICK))
  end)
end)
