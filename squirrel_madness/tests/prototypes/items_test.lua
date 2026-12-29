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

  it("lets the player choose squirrels on belts as a signal and a filter, but does not explain them as an item", function()
    local placeholder = prototypes.item[constants.names.belt_placeholder]
    assert.is_false(placeholder.hidden)
    assert.is_true(placeholder.hidden_in_factoriopedia)
  end)
end)
