-- Behavioral tests for scripts/util/technologies.lua. The real relocation
-- technology of the player force is switched on and off.

local constants = require("scripts.constants")
local technologies = require("scripts.util.technologies")

local RELOCATION = constants.technologies.wildlife_relocation

describe("util.technologies submodule", function()
  local force ---@type LuaForce
  local was_researched

  before_each(function()
    force = game.forces["player"]
    was_researched = force.technologies[RELOCATION].researched
  end)

  after_each(function()
    force.technologies[RELOCATION].researched = was_researched
  end)

  it("tells whether the force has researched the technology", function()
    force.technologies[RELOCATION].researched = false
    assert.is_false(technologies.force_has_technology(force, RELOCATION))

    force.technologies[RELOCATION].researched = true
    assert.is_true(technologies.force_has_technology(force, RELOCATION))
  end)

  it("does not report a technology that does not exist", function()
    assert.is_falsy(technologies.force_has_technology(force, "no-such-technology"))
  end)

  it("reports no technology without a usable force", function()
    local researched = {[RELOCATION] = {valid = true, researched = true}}

    assert.is_true(technologies.force_has_technology(({valid = true, technologies = researched}) --[[@as LuaForce]], RELOCATION))
    assert.is_false(technologies.force_has_technology(nil, RELOCATION))
    assert.is_false(technologies.force_has_technology(({valid = false, technologies = researched}) --[[@as LuaForce]], RELOCATION))
    assert.is_false(technologies.force_has_technology(({valid = true}) --[[@as LuaForce]], RELOCATION))
  end)
end)
