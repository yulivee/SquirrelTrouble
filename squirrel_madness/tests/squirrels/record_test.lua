-- Behavioral tests for scripts/squirrels/record.lua. Exercises the real record
-- bookkeeping against live squirrel entities and storage: the squirrel store and
-- the region and entity indexes must always agree.

local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local stash = require("scripts.squirrels.stash")

local ORIGIN = {x = 340, y = 340}
local REGION_X, REGION_Y = 5, -3
local REGION_KEY = "5,-3"
local SPAWN_TICK = 4321

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function reset_record_storage()
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_region_activity = {}
  storage.squirrel_stash_target_counts = {}
end

local function region_entry()
  return (storage.squirrel_region_index[surface().index] or {})[REGION_KEY]
end

describe("squirrels.record submodule", function()
  local entities = {}

  before_each(function()
    entities = {}
    reset_record_storage()
    surface().request_to_generate_chunks(ORIGIN, 1)
    surface().force_generate_chunk_requests()
  end)

  after_each(function()
    for _, entity in ipairs(entities) do
      if entity.valid then
        entity.destroy()
      end
    end
    reset_record_storage()
  end)

  local function new_entity()
    local entity = surface().create_entity({
      name = constants.names.squirrel,
      position = {x = ORIGIN.x + #entities * 2, y = ORIGIN.y},
      force = game.forces[constants.squirrel_force_name] or game.forces["player"]
    })
    assert.is_not_nil(entity)
    entities[#entities + 1] = entity
    return entity
  end

  ---@param entity LuaEntity?
  ---@return SquirrelRecord?
  local function new_record(entity)
    return record_ops.create_record(entity or new_entity(), ORIGIN, REGION_X, REGION_Y, SPAWN_TICK)
  end

  describe("create_record", function()
    it("stores the record under its squirrel id", function()
      local entity = new_entity()

      local record = new_record(entity)

      assert.equal(record, storage.squirrels[record.squirrel_id])
      assert.equal(entity, record.entity)
    end)

    it("indexes the squirrel by its entity", function()
      local entity = new_entity()

      local record = new_record(entity)

      assert.equal(record.squirrel_id, storage.squirrel_entity_index[entity.unit_number])
    end)

    it("counts every squirrel in its region", function()
      local first = new_record()
      local second = new_record()

      assert.same({
        ids = {[first.squirrel_id] = true, [second.squirrel_id] = true},
        count = 2
      }, region_entry())
    end)

    it("keeps its own copy of the home position", function()
      local home = {x = 10, y = 20}
      local record = record_ops.create_record(new_entity(), home, REGION_X, REGION_Y, SPAWN_TICK)

      home.x = 99

      assert.same({x = 10, y = 20}, record.home_position)
    end)

    it("notes the spawn tick for the region", function()
      new_record()

      local activity = storage.squirrel_region_activity[surface().index][REGION_KEY]
      assert.equal(SPAWN_TICK, activity.last_spawn_tick)
    end)

    it("creates nothing for an invalid entity", function()
      local entity = new_entity()
      entity.destroy()

      assert.is_nil(new_record(entity))
      assert.same({}, storage.squirrels)
    end)
  end)

  describe("remove_record", function()
    it("drops the record", function()
      local record = new_record()

      record_ops.remove_record(record.squirrel_id)

      assert.is_nil(storage.squirrels[record.squirrel_id])
    end)

    it("drops the entity index entry", function()
      local entity = new_entity()
      local record = new_record(entity)

      record_ops.remove_record(record.squirrel_id)

      assert.is_nil(storage.squirrel_entity_index[entity.unit_number])
    end)

    it("keeps counting the squirrels that stay in the region", function()
      local leaving = new_record()
      local staying = new_record()

      record_ops.remove_record(leaving.squirrel_id)

      assert.same({ids = {[staying.squirrel_id] = true}, count = 1}, region_entry())
    end)

    it("drops the region entry when the last squirrel leaves", function()
      local record = new_record()
      assert.is_not_nil(region_entry())

      record_ops.remove_record(record.squirrel_id)

      assert.is_nil(region_entry())
    end)

    it("releases the stash that the squirrel claimed", function()
      local record = new_record()
      stash.set_record_stash(record, 7)
      assert.equal(1, storage.squirrel_stash_target_counts[7])

      record_ops.remove_record(record.squirrel_id)

      assert.is_nil(storage.squirrel_stash_target_counts[7])
    end)

    it("leaves other squirrels alone when the id is unknown", function()
      local record = new_record()

      record_ops.remove_record(record.squirrel_id + 1)

      assert.equal(record, storage.squirrels[record.squirrel_id])
      assert.equal(1, region_entry().count)
    end)
  end)

  describe("index_record", function()
    it("counts a squirrel once when it is indexed twice", function()
      local record = new_record()

      record_ops.index_record(record)

      assert.equal(1, region_entry().count)
    end)
  end)

  describe("replace_record_entity", function()
    it("points the record and the entity index at the replacement", function()
      local old_entity = new_entity()
      local record = new_record(old_entity)
      local replacement = new_entity()

      assert.equal(replacement, record_ops.replace_record_entity(record, replacement))

      assert.equal(replacement, record.entity)
      assert.equal(replacement.unit_number, record.entity_unit_number)
      assert.same({[replacement.unit_number] = record.squirrel_id}, storage.squirrel_entity_index)
    end)

    it("refuses an invalid replacement and keeps the old entity", function()
      local old_entity = new_entity()
      local record = new_record(old_entity)
      local replacement = new_entity()
      replacement.destroy()

      assert.is_nil(record_ops.replace_record_entity(record, replacement))

      assert.equal(old_entity, record.entity)
      assert.equal(old_entity.unit_number, record.entity_unit_number)
      assert.same({[old_entity.unit_number] = record.squirrel_id}, storage.squirrel_entity_index)
    end)
  end)
end)
