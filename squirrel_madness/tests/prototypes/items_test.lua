-- Tests of the item definitions.

local constants = require("scripts.constants")

describe("item prototypes", function()
  it("keeps nuts lightweight enough to read sensibly in rocket logistics", function()
    local nut = prototypes.item[constants.names.nut]
    local wood = prototypes.item["wood"]

    assert.is_not_nil(nut)
    assert.is_not_nil(wood)
    assert.is_true(nut.weight > 0)
    assert.is_true(nut.weight < wood.weight)
  end)

  it("hides the placeholder that lies under a squirrel on a belt", function()
    assert.is_true(prototypes.item[constants.names.belt_placeholder].hidden)
  end)
end)
