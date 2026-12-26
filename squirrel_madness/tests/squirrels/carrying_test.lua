-- Behavioral tests for scripts/squirrels/carrying.lua. Real squirrels, stashes, and items on the
-- ground show what happens to the cargo.

local constants = require("scripts.constants")
local carrying = require("scripts.squirrels.carrying")
local field = require("tests.squirrels.field")
local record_ops = require("scripts.squirrels.record")
local regions = require("scripts.regions.module")

local at = field.at
local surface = field.surface

-- No surface has this index, so a squirrel there can have no stash.
local MISSING_SURFACE_INDEX = 9999

local function spawn_squirrel()
  local coord = regions.position_to_region_coord(field.CENTER)
  local squirrel = surface().create_entity({name = constants.names.squirrel, position = field.CENTER, force = "neutral"})
  assert.is_not_nil(squirrel)
  return record_ops.create_record(squirrel, field.CENTER, coord.x, coord.y, field.TICK)
end

describe("squirrels.carrying submodule", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  it("stores carried loot and refreshes the render", function()
    local record = spawn_squirrel()
    carrying.set_carrying(record, record.entity, constants.names.nut, 3)

    assert.equal(constants.names.nut, record.carrying.name)
    assert.equal(3, record.carrying.count)
    assert.equal(constants.names.nut, record.last_loot_name)
    assert.is_true(record.render_id.valid)
    assert.equal("3", record.render_count_id.text)
  end)

  it("accumulates count when carrying more of the same item", function()
    local record = {}
    carrying.set_carrying(record, nil, constants.names.nut, 3)
    carrying.set_carrying(record, nil, constants.names.nut, 4)

    assert.equal(7, record.carrying.count)
  end)

  it("reports carried count only for the matching item", function()
    local record = {carrying = {name = constants.names.nut, count = 5}}

    assert.equal(5, carrying.carrying_count(record, constants.names.nut))
    assert.equal(0, carrying.carrying_count(record, "wood"))
  end)

  it("derives remaining capacity from the item stack size and caps at zero", function()
    local record = {}
    local stack = carrying.carrying_stack_size(constants.names.nut)

    assert.is_true(stack >= 1)
    assert.equal(stack, carrying.carrying_remaining_capacity(record, constants.names.nut))

    carrying.set_carrying(record, nil, constants.names.nut, stack + 5)
    assert.equal(0, carrying.carrying_remaining_capacity(record, constants.names.nut))
  end)

  it("treats an empty squirrel as already deposited", function()
    local record = spawn_squirrel()

    assert.is_true(carrying.deposit(record, record.entity))
    assert.equal(0, surface().count_entities_filtered({area = {at(-9, -9), at(9, 9)}, name = constants.names.stash}))
  end)

  it("deposits carried loot into the stash and clears it", function()
    local record = spawn_squirrel()
    carrying.set_carrying(record, record.entity, constants.names.nut, 4)

    local ok = carrying.deposit(record, record.entity)

    assert.is_true(ok)
    assert.is_nil(record.carrying)
    assert.is_nil(record.render_id)
    local stash = storage.squirrel_stashes[surface().index][record.stash_id].entity
    assert.equal(4, stash.get_inventory(defines.inventory.chest).get_item_count(constants.names.nut))
  end)

  it("keeps carried loot when no stash is available", function()
    -- A stash cannot stand on water, and the search for a place ends before the water does.
    local radius = constants.squirrel_stash_search_radius + 2
    local water, before = {}, {}
    for dx = -radius, radius do
      for dy = -radius, radius do
        local position = at(dx, dy)
        water[#water + 1] = {name = "water", position = position}
        before[#before + 1] = {name = surface().get_tile(position.x, position.y).name, position = position}
      end
    end
    surface().set_tiles(water, true)
    local record = spawn_squirrel()
    record.carrying = {name = constants.names.nut, count = 4}

    local ok = carrying.deposit(record, record.entity)
    surface().set_tiles(before, true)

    assert.is_false(ok)
    assert.equal(4, record.carrying.count)
  end)

  it("spills carried loot on the ground when no stash is available", function()
    local record = spawn_squirrel()
    record.surface_index = MISSING_SURFACE_INDEX
    carrying.set_carrying(record, record.entity, constants.names.nut, 4)

    carrying.deposit_or_spill(record, record.entity)

    local spilled = 0
    for _, item in ipairs(surface().find_entities_filtered({name = "item-on-ground", position = field.CENTER, radius = 8})) do
      if item.stack.name == constants.names.nut then
        spilled = spilled + item.stack.count
      end
    end
    assert.equal(4, spilled)
    assert.is_nil(record.carrying)
    assert.is_nil(record.render_id)
  end)
end)
