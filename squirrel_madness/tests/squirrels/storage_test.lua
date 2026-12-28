-- Behavioral tests for scripts/squirrels/storage.lua. Each accessor must work
-- on a save without its table, keep what is already stored, and put new
-- entries into storage, so that they are saved with the game.

local scene = require("tests.scene")
local storage_ops = require("scripts.squirrels.storage")

-- accessor -> key in storage
local STORES = {
  get_squirrel_store = "squirrels",
  get_entity_squirrel_index = "squirrel_entity_index",
  get_stash_target_counts = "squirrel_stash_target_counts",
  get_target_cooldowns = "squirrel_target_cooldowns",
  get_active_belt_riders = "squirrel_active_belt_riders"
}

local SURFACE_STORES = {
  get_surface_stashes = "squirrel_stashes",
  get_surface_region_activity = "squirrel_region_activity",
  get_surface_region_index = "squirrel_region_index",
  get_surface_stashes_by_region = "squirrel_stashes_by_region"
}

local ID_COUNTERS = {
  next_squirrel_id = "next_squirrel_id",
  next_stash_id = "next_squirrel_stash_id"
}

describe("squirrels.storage submodule", function()
  before_each(function()
    scene.set_up()
    for _, keys in ipairs({STORES, SURFACE_STORES, ID_COUNTERS}) do
      for _, key in pairs(keys) do
        storage[key] = nil
      end
    end
  end)
  after_each(scene.tear_down)

  for accessor, key in pairs(STORES) do
    it("creates storage." .. key .. " once and keeps its content", function()
      local get_store = storage_ops[accessor] ---@type fun(): table
      local store = get_store()
      assert.are.same({}, store)
      store[7] = "kept"

      assert.are.same({[7] = "kept"}, get_store())
      assert.are.same({[7] = "kept"}, storage[key])
    end)
  end

  for accessor, key in pairs(SURFACE_STORES) do
    it("creates storage." .. key .. " for each surface and keeps its content", function()
      local get_store = storage_ops[accessor] ---@type fun(surface_index: integer): table
      local first = get_store(1)
      assert.are.same({}, first)
      first["3,4"] = "kept"
      assert.are.same({}, get_store(2))

      assert.are.same({["3,4"] = "kept"}, get_store(1))
      assert.are.same({[1] = {["3,4"] = "kept"}, [2] = {}}, storage[key])
    end)
  end

  for accessor, key in pairs(ID_COUNTERS) do
    it("counts up storage." .. key .. " from 1 and goes on from a stored value", function()
      assert.equal(1, storage_ops[accessor]())
      assert.equal(2, storage_ops[accessor]())

      storage[key] = 41
      assert.equal(41, storage_ops[accessor]())
      assert.equal(42, storage_ops[accessor]())
    end)
  end

  it("creates an empty squirrel entry for a region and keeps its content", function()
    local entry = storage_ops.get_region_squirrel_entry(1, 3, -4)
    assert.are.same({ids = {}, count = 0}, entry)
    entry.ids[9] = true
    entry.count = 1

    assert.are.same({ids = {[9] = true}, count = 1}, storage_ops.get_region_squirrel_entry(1, 3, -4))
    assert.are.same({ids = {}, count = 0}, storage_ops.get_region_squirrel_entry(1, 3, 4))
    assert.are.same({ids = {[9] = true}, count = 1}, storage.squirrel_region_index[1]["3,-4"])
  end)

  it("creates an empty stash entry for a region and keeps its content", function()
    local entry = storage_ops.get_region_stash_entry(1, 3, -4)
    assert.are.same({ids = {}}, entry)
    entry.ids[9] = true

    assert.are.same({ids = {[9] = true}}, storage_ops.get_region_stash_entry(1, 3, -4))
    assert.are.same({ids = {}}, storage_ops.get_region_stash_entry(1, 3, 4))
    assert.are.same({ids = {[9] = true}}, storage.squirrel_stashes_by_region[1]["3,-4"])
  end)

  it("reads the coordinates back from a region key", function()
    assert.equal("12,-7", storage_ops.region_key(12, -7))

    local region_x, region_y = storage_ops.parse_region_key("12,-7")
    assert.equal(12, region_x)
    assert.equal(-7, region_y)
  end)

  it("finds the record of a squirrel, and its entity while that is valid", function()
    local entity = scene.track_entity(scene.surface().create_entity({name = "wooden-chest", position = {x = 0, y = 0}}))
    local record = {entity = entity}
    storage_ops.get_squirrel_store()[7] = record --[[@as SquirrelRecord]]

    local found_record, found_entity = storage_ops.find_squirrel(7)
    assert.equal(record, found_record)
    assert.equal(entity, found_entity)

    entity.destroy()
    found_record, found_entity = storage_ops.find_squirrel(7)
    assert.equal(record, found_record)
    assert.is_nil(found_entity)
  end)

  it("finds no squirrel without an id or with an unknown one", function()
    assert.is_nil(storage_ops.find_squirrel(nil))
    assert.is_nil(storage_ops.find_squirrel(8))
  end)

  it("reads no coordinates from a text that is not a region key", function()
    for _, key in ipairs({"", "12", "12,", "x12,7", "12,7x", "1:12:7"}) do
      local region_x, region_y = storage_ops.parse_region_key(key)
      assert.is_nil(region_x)
      assert.is_nil(region_y)
    end
    assert.is_nil(storage_ops.parse_region_key(nil))
  end)
end)
