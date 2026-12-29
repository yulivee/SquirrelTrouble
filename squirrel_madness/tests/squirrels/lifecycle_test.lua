-- Behavioral tests for scripts/squirrels/lifecycle.lua. Real squirrels, stashes, and belts show how a squirrel
-- enters the world, what each way out does with its loot, and that no way out leaves anything of it behind.

local belt_ops = require("scripts.squirrels.belt")
local carrying_ops = require("scripts.squirrels.carrying")
local constants = require("scripts.constants")
local field = require("tests.squirrels.field")
local lifecycle = require("scripts.squirrels.lifecycle")
local stash_ops = require("scripts.squirrels.stash")

local at = field.at
local surface = field.surface

local NUT = constants.names.nut
local REGION_X, REGION_Y = 5, -3
local REGION_KEY = "5,-3"
local HOME = at(-10, 0)
-- Far enough from the home that loot at one place does not count for the other.
local AWAY = at(10, 0)
-- No surface has this index.
local MISSING_SURFACE_INDEX = 9999

---@param position MapPosition?
---@return SquirrelRecord
local function spawn(position)
  local record = lifecycle.spawn(surface(), position or HOME, REGION_X, REGION_Y, field.TICK)
  assert.is_not_nil(record)
  return record --[[@as SquirrelRecord]]
end

-- A squirrel that walked away from its home and carries nuts.
---@param count integer
---@return SquirrelRecord
local function spawn_with_nuts(count)
  local record = spawn()
  assert.is_true(record.entity.teleport(AWAY))
  carrying_ops.set_carrying(record, record.entity, NUT, count)
  return record
end

---@param position MapPosition? nil counts the nuts in the whole field
---@return integer
local function nuts_on_ground(position)
  local count = 0
  for _, item in ipairs(surface().find_entities_filtered({
    name = "item-on-ground",
    position = position or field.CENTER,
    radius = position and 8 or 30
  })) do
    if item.stack.name == NUT then
      count = count + item.stack.count
    end
  end
  return count
end

---@return LuaEntity[]
local function stashes()
  return surface().find_entities_filtered({name = constants.names.stash, position = field.CENTER, radius = 30})
end

---@param stash LuaEntity
---@return LuaInventory
local function inventory_of(stash)
  return stash.get_inventory(defines.inventory.chest) --[[@as LuaInventory]]
end

---@param record SquirrelRecord
---@return LuaEntity
local function claim_stash(record)
  local stash = field.place(constants.names.stash, at(10, 4))
  stash_ops.set_record_stash(record, stash_ops.register_stash(stash, REGION_X, REGION_Y))
  return stash
end

describe("squirrels.lifecycle submodule", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  describe("spawn", function()
    it("puts a squirrel of the squirrel force at the position", function()
      local entity = spawn().entity

      assert.equal(constants.names.squirrel, entity.name)
      assert.equal(constants.squirrel_force_name, entity.force.name)
      assert.equal(surface(), entity.surface)
      assert.same(HOME, {x = entity.position.x, y = entity.position.y})
    end)

    it("returns the stored record with the given home, region, and tick", function()
      local record = spawn()

      assert.equal(record, storage.squirrels[record.squirrel_id])
      assert.same(HOME, record.home_position)
      assert.equal(surface().index, record.surface_index)
      assert.equal(REGION_X, record.region_x)
      assert.equal(REGION_Y, record.region_y)
      assert.equal(field.TICK, record.next_decision_tick)
    end)

    it("makes the squirrel known by its entity and its region", function()
      local record = spawn()

      assert.same({[record.entity.unit_number] = record.squirrel_id}, storage.squirrel_entity_index)
      assert.same(
        {ids = {[record.squirrel_id] = true}, count = 1},
        storage.squirrel_region_index[surface().index][REGION_KEY]
      )
    end)

    it("does not look for another position when something stands there", function()
      field.place("wooden-chest", HOME)

      local entity = spawn(HOME).entity

      assert.same(HOME, {x = entity.position.x, y = entity.position.y})
    end)
  end)

  describe("every way out", function()
    ---@type table<string, fun(record: SquirrelRecord)>
    local WAYS_OUT = {
      put_away = function(record)
        lifecycle.put_away(record, record.entity)
      end,
      remove_killed = function(record)
        lifecycle.remove_killed(record, record.entity)
      end,
      remove_vanished = function(record)
        record.entity.destroy()
        lifecycle.remove_vanished(record)
      end,
      discard = lifecycle.discard
    }

    for name, leave in pairs(WAYS_OUT) do
      it("removes only the records of its own squirrel: " .. name, function()
        local staying = spawn(at(0, 10))
        local leaving = spawn_with_nuts(4)
        claim_stash(leaving)

        leave(leaving)

        assert.same({[staying.squirrel_id] = staying}, storage.squirrels)
        assert.same({[staying.entity.unit_number] = staying.squirrel_id}, storage.squirrel_entity_index)
        assert.same(
          {ids = {[staying.squirrel_id] = true}, count = 1},
          storage.squirrel_region_index[surface().index][REGION_KEY]
        )
        assert.same({}, storage.squirrel_stash_target_counts)
        assert.is_true(staying.entity.valid)
      end)

      it("removes the picture of the loot: " .. name, function()
        local record = spawn_with_nuts(4)
        local picture, count = record.render_id, record.render_count_id
        ---@cast picture -?
        ---@cast count -?
        assert.is_true(picture.valid and count.valid)

        leave(record)

        assert.is_false(picture.valid)
        assert.is_false(count.valid)
      end)

      it("ends the block of the belt under the squirrel: " .. name, function()
        local belt = field.place("transport-belt", AWAY)
        local record = spawn()
        belt_ops.begin_belt_ride(record, record.entity, belt, field.TICK)
        -- The game shows the change of a belt only in the next tick, so the count stands for the block.
        assert.same({[tostring(belt.unit_number)] = 1}, storage.squirrel_belt_block_counts)
        assert.same({[record.squirrel_id] = true}, storage.squirrel_active_belt_riders)

        leave(record)

        assert.same({}, storage.squirrel_belt_block_counts)
        assert.same({}, storage.squirrel_active_belt_riders)
      end)
    end
  end)

  describe("put_away", function()
    it("removes the squirrel and puts its loot into a new stash", function()
      local record = spawn_with_nuts(4)
      local entity = record.entity

      lifecycle.put_away(record, entity)

      assert.is_false(entity.valid)
      assert.equal(1, #stashes())
      assert.equal(4, inventory_of(stashes()[1] --[[@as LuaEntity]]).get_item_count(NUT))
      assert.equal(0, nuts_on_ground())
    end)

    it("drops at the squirrel what does not fit into the stash", function()
      local record = spawn_with_nuts(8)
      local inventory = inventory_of(claim_stash(record))
      inventory.insert({name = NUT, count = 100000})
      local full = inventory.get_item_count(NUT)
      inventory.remove({name = NUT, count = 3})

      lifecycle.put_away(record, record.entity)

      assert.equal(full, inventory.get_item_count(NUT))
      assert.equal(5, nuts_on_ground(AWAY))
    end)

    it("makes no stash for a squirrel without loot", function()
      local record = spawn()
      local entity = record.entity

      lifecycle.put_away(record, entity)

      assert.is_false(entity.valid)
      assert.same({}, stashes())
    end)
  end)

  describe("remove_killed", function()
    it("drops the loot at the squirrel, not at its home or in its stash", function()
      local record = spawn_with_nuts(4)
      local stash = claim_stash(record)

      lifecycle.remove_killed(record, record.entity)

      assert.equal(4, nuts_on_ground(AWAY))
      assert.equal(4, nuts_on_ground())
      assert.is_true(inventory_of(stash).is_empty())
    end)

    it("leaves the entity to the game", function()
      local record = spawn()

      lifecycle.remove_killed(record, record.entity)

      assert.is_true(record.entity.valid)
    end)
  end)

  describe("remove_vanished", function()
    it("drops the loot at the home", function()
      local record = spawn_with_nuts(4)
      record.entity.destroy()

      lifecycle.remove_vanished(record)

      assert.equal(4, nuts_on_ground(HOME))
      assert.equal(4, nuts_on_ground())
      assert.same({}, stashes())
    end)

    it("gives up the loot when the surface is gone too", function()
      local record = spawn_with_nuts(4)
      record.entity.destroy()
      record.surface_index = MISSING_SURFACE_INDEX

      lifecycle.remove_vanished(record)

      assert.same({}, storage.squirrels)
      assert.equal(0, nuts_on_ground())
    end)
  end)

  describe("discard", function()
    it("removes the squirrel together with its loot", function()
      local record = spawn_with_nuts(4)
      local entity = record.entity

      assert.is_true(lifecycle.discard(record))

      assert.is_false(entity.valid)
      assert.equal(0, nuts_on_ground())
      assert.same({}, stashes())
    end)

    it("reports that a vanished squirrel had no entity, and removes its record", function()
      local record = spawn_with_nuts(4)
      record.entity.destroy()

      assert.is_false(lifecycle.discard(record))

      assert.same({}, storage.squirrels)
      assert.equal(0, nuts_on_ground())
    end)
  end)
end)
