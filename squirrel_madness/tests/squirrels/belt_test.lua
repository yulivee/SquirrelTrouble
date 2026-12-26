-- Behavioral tests for scripts/squirrels/belt.lua. Exercises the
-- belt mechanics against a live transport
-- belt and rider entity plus real storage, so the ongoing decomposition of the
-- squirrel runtime cannot silently change belt riding, blocking or theft.

local constants = require("scripts.constants")
local belt = require("scripts.squirrels.belt")

local BELT_POS = {x = 220, y = 220}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function reset_belt_storage()
  storage.squirrel_active_belt_riders = {}
  storage.squirrel_belt_block_counts = {}
  storage.squirrels = {}
end

describe("squirrels.belt submodule", function()
  local belt_entity ---@type LuaEntity
  local rider

  before_each(function()
    reset_belt_storage()
    surface().request_to_generate_chunks(BELT_POS, 1)
    surface().force_generate_chunk_requests()
    for _, entity in ipairs(surface().find_entities_filtered({
      area = {{BELT_POS.x - 10, BELT_POS.y - 10}, {BELT_POS.x + 10, BELT_POS.y + 10}},
      type = "transport-belt"
    })) do
      entity.destroy()
    end

    belt_entity = surface().create_entity({
      name = "transport-belt",
      position = BELT_POS,
      force = game.forces.player,
      direction = defines.direction.east
    }) --[[@as LuaEntity]]
    assert.is_not_nil(belt_entity)

    local squirrel_force = game.forces[constants.squirrel_force_name] or game.forces.player
    rider = surface().create_entity({
      name = constants.names.squirrel,
      position = {x = BELT_POS.x, y = BELT_POS.y},
      force = squirrel_force
    })
    assert.is_not_nil(rider)
  end)

  after_each(function()
    if rider and rider.valid then
      rider.destroy()
    end
    if belt_entity and belt_entity.valid then
      belt_entity.destroy()
    end
    reset_belt_storage()
  end)

  it("begins a belt ride: blocks the belt, registers the rider, records the ride", function()
    local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]

    belt.begin_belt_ride(record, rider, belt_entity, 100)

    assert.is_not_nil(record.belt_ride)
    assert.is_true(storage.squirrel_active_belt_riders[1])
    assert.is_false(belt_entity.active)
    assert.equal("belt", record.target.target_type)
  end)

  it("clears a belt ride: releases the block and deregisters the rider", function()
    local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
    belt.begin_belt_ride(record, rider, belt_entity, 100)

    local function total_blocks()
      local total = 0
      for _, count in pairs(storage.squirrel_belt_block_counts) do
        total = total + count
      end
      return total
    end

    assert.equal(1, total_blocks())

    belt.clear_belt_ride(record)

    assert.is_nil(record.belt_ride)
    assert.is_nil(storage.squirrel_active_belt_riders[1])
    -- The block count is the deterministic contract. (belt_entity.active toggles
    -- back to true here too, but Factorio only reflects that on the next tick,
    -- and begin/clear run on the same tick in this test.)
    assert.equal(0, total_blocks())
  end)

  it("removes items from a belt transport line", function()
    local line = belt_entity.get_transport_line(defines.transport_line.left_line)
    line.insert_at_back({name = constants.names.nut, count = 1})

    local removed = belt.remove_belt_item(belt_entity, constants.names.nut, 1)

    assert.is_true(removed >= 1)
  end)

  it("ends the ride when the belt is no longer valid", function()
    local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
    belt.begin_belt_ride(record, rider, belt_entity, 100)
    belt_entity.destroy()

    local advanced = belt.advance_belt_ride(record, rider, 110)

    assert.is_false(advanced)
    assert.is_nil(record.belt_ride)
  end)

  describe("with two squirrels on one belt", function()
    local second_rider ---@type LuaEntity
    local records ---@type SquirrelRecord[]

    before_each(function()
      second_rider = surface().create_entity({
        name = constants.names.squirrel,
        position = BELT_POS,
        force = game.forces[constants.squirrel_force_name] or game.forces.player
      }) --[[@as LuaEntity]]
      records = {}
      for id, entity in ipairs({rider, second_rider}) do
        records[id] = ({squirrel_id = id, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
        storage.squirrels[id] = records[id]
        belt.begin_belt_ride(records[id], entity, belt_entity, 100)
      end
      assert.same({[tostring(belt_entity.unit_number)] = 2}, storage.squirrel_belt_block_counts)
    end)

    after_each(function()
      second_rider.destroy()
    end)

    it("keeps the count through the cleanup until the last squirrel leaves", function()
      local key = tostring(belt_entity.unit_number)

      belt.forget_unused_belt_blocks()
      assert.same({[key] = 2}, storage.squirrel_belt_block_counts)

      belt.clear_belt_ride(records[1])
      belt.forget_unused_belt_blocks()
      assert.same({[key] = 1}, storage.squirrel_belt_block_counts)

      belt.clear_belt_ride(records[2])
      assert.same({}, storage.squirrel_belt_block_counts)
    end)

    it("forgets the count when the belt is gone", function()
      belt_entity.destroy()

      belt.clear_belt_ride(records[1])
      assert.same({}, storage.squirrel_belt_block_counts)

      belt.clear_belt_ride(records[2])
      assert.same({}, storage.squirrel_belt_block_counts)
    end)

    it("keeps the count of a new belt on the same tile", function()
      belt_entity.destroy()
      belt_entity = surface().create_entity({
        name = "transport-belt",
        position = BELT_POS,
        force = game.forces.player,
        direction = defines.direction.east
      }) --[[@as LuaEntity]]
      belt.clear_belt_ride(records[2])
      belt.begin_belt_ride(records[2], second_rider, belt_entity, 110)

      belt.clear_belt_ride(records[1])

      assert.same({[tostring(belt_entity.unit_number)] = 1}, storage.squirrel_belt_block_counts)
    end)
  end)

  it("forgets the count of a replaced belt when the squirrel rides on to the next belt", function()
    belt_entity.destroy()
    local belts = {} ---@type LuaEntity[]
    for index = 1, 2 do
      belts[index] = surface().create_entity({
        name = "transport-belt",
        position = {x = BELT_POS.x + index - 1, y = BELT_POS.y},
        force = game.forces.player,
        direction = defines.direction.east
      }) --[[@as LuaEntity]]
    end
    local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
    belt.begin_belt_ride(record, rider, belts[1], 100)
    belts[1].destroy()
    belt_entity = surface().create_entity({
      name = "transport-belt",
      position = BELT_POS,
      force = game.forces.player,
      direction = defines.direction.east
    }) --[[@as LuaEntity]]

    belt.advance_belt_ride(record, rider, 130)

    assert.equal(belts[2], record.belt_ride.belt.entity)
    assert.same({[tostring(belts[2].unit_number)] = 1}, storage.squirrel_belt_block_counts)
    belts[2].destroy()
  end)

  describe("on an underground belt", function()
    local entrance ---@type LuaEntity?
    local exit ---@type LuaEntity?

    before_each(function()
      belt_entity.destroy()
      entrance = surface().create_entity({
        name = "underground-belt",
        position = BELT_POS,
        force = game.forces.player,
        direction = defines.direction.east,
        type = "input"
      })
      exit = surface().create_entity({
        name = "underground-belt",
        position = {x = BELT_POS.x + 4, y = BELT_POS.y},
        force = game.forces.player,
        direction = defines.direction.east,
        type = "output"
      })
      assert.is_not_nil(entrance)
      assert.is_not_nil(exit)
    end)

    after_each(function()
      entrance.destroy()
      exit.destroy()
    end)

    it("carries the rider from the entrance to the exit", function()
      local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
      belt.begin_belt_ride(record, rider, entrance, 100)

      belt.advance_belt_ride(record, rider, 130)

      assert.equal(exit, record.belt_ride.belt.entity)
    end)

    it("keeps the rider at an exit that leads nowhere", function()
      local record = ({squirrel_id = 1, surface_index = surface().index, target = {line_index = 1}}) --[[@as SquirrelRecord]]
      belt.begin_belt_ride(record, rider, exit, 100)

      belt.advance_belt_ride(record, rider, 130)

      assert.equal(exit, record.belt_ride.belt.entity)
    end)
  end)

  it("prunes active-rider entries that no longer have a record", function()
    storage.squirrel_active_belt_riders[999] = true

    belt.advance_active_belt_riders(200)

    assert.is_nil(storage.squirrel_active_belt_riders[999])
  end)
end)
