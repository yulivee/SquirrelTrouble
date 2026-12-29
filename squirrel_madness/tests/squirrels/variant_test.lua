-- Behavioral tests for scripts/squirrels/variant.lua. Swaps the entity variant
-- of real squirrels and checks what the squirrel keeps, against live entities
-- and real storage.

local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local scene = require("tests.scene")
local variant = require("scripts.squirrels.variant")

local ORIGIN = {x = 2400, y = 2400}
local REGION_X, REGION_Y = 18, 18

local WALKING = constants.names.squirrel
local SITTING = constants.names.squirrel_sitting

local function player()
  return game.players[1]
end

---@param name string
---@return LuaEntity
local function spawn(name)
  local entity = scene.surface().create_entity({name = name, position = ORIGIN, force = "neutral"})
  assert.is_not_nil(entity)
  ---@cast entity -?
  return entity
end

-- Call this inside a test, not in before_each: the squirrel must not get a tick to walk or turn.
---@param name string
---@return SquirrelRecord
---@return LuaEntity
local function spawn_tracked(name)
  local entity = spawn(name)
  local record = record_ops.create_record(entity, ORIGIN, REGION_X, REGION_Y, game.tick)
  assert.is_not_nil(record)
  ---@cast record -?
  return record, entity
end

describe("squirrels.variant swap", function()
  before_each(function()
    scene.set_up(ORIGIN)
  end)
  after_each(scene.tear_down)

  it("keeps the health of a hurt squirrel", function()
    local record, squirrel = spawn_tracked(WALKING)
    squirrel.health = 4

    local sitting = variant.ensure_entity_variant(record, SITTING)
    assert.equal(SITTING, sitting.name)
    assert.equal(4, sitting.health)

    local walking = variant.ensure_entity_variant(record, WALKING)
    assert.equal(WALKING, walking.name)
    assert.equal(4, walking.health)
  end)

  it("keeps the quality of the squirrel", function()
    local entity = scene.surface().create_entity({
      name = WALKING, position = ORIGIN, force = "neutral", quality = "quality-unknown"
    })
    local record = record_ops.create_record(entity, ORIGIN, REGION_X, REGION_Y, game.tick)

    assert.equal("quality-unknown", variant.ensure_entity_variant(record, SITTING).quality.name)
  end)

  it("keeps the squirrel selected", function()
    local record, squirrel = spawn_tracked(WALKING)
    player().selected = squirrel
    assert.equal(squirrel, player().selected)

    local sitting = variant.ensure_entity_variant(record, SITTING)

    assert.equal(sitting, player().selected)
    player().selected = nil
  end)

  it("does not select a squirrel that the player did not select", function()
    local record = spawn_tracked(WALKING)
    player().selected = nil

    variant.ensure_entity_variant(record, SITTING)

    assert.is_nil(player().selected)
  end)

  -- The game always reports direction 0 for a unit, so these tests read the orientation.
  it("turns the squirrel to the direction that the caller passes", function()
    local record, squirrel = spawn_tracked(WALKING)
    squirrel.orientation = 0.75

    local sitting = variant.ensure_entity_variant(record, SITTING, defines.direction.east)
    assert.equal(0.25, sitting.orientation)

    local walking = variant.ensure_entity_variant(record, WALKING, defines.direction.south)
    assert.equal(0.5, walking.orientation)
  end)

  it("keeps the way the squirrel faces when the caller passes no direction", function()
    local record, squirrel = spawn_tracked(SITTING)
    squirrel.orientation = 0.75

    local walking = variant.ensure_entity_variant(record, WALKING)

    assert.equal(0.75, walking.orientation)
  end)

  it("keeps the record and points it and the entity index to the new entity", function()
    local record = spawn_tracked(WALKING)
    -- Without the casts below, EmmyLua suggests comparing squirrel_id with itself.
    local squirrel_id = record.squirrel_id

    local sitting = variant.ensure_entity_variant(record, SITTING)
    assert.equal(squirrel_id, (record --[[@as SquirrelRecord]]).squirrel_id)
    assert.equal(sitting, record.entity)
    assert.same({[sitting.unit_number] = squirrel_id}, storage.squirrel_entity_index)

    local walking = variant.ensure_entity_variant(record, WALKING)
    assert.equal(squirrel_id, (record --[[@as SquirrelRecord]]).squirrel_id)
    assert.equal(walking, record.entity)
    assert.same({[walking.unit_number] = squirrel_id}, storage.squirrel_entity_index)
  end)

  it("removes the old entity", function()
    local record, squirrel = spawn_tracked(WALKING)

    local sitting = variant.ensure_entity_variant(record, SITTING)
    assert.is_false(squirrel.valid)

    variant.ensure_entity_variant(record, WALKING)
    assert.is_false(sitting.valid)
  end)

  it("only turns a squirrel that already has the variant", function()
    local record, squirrel = spawn_tracked(SITTING)
    local unit_number = squirrel.unit_number
    squirrel.orientation = 0.75

    local result = variant.ensure_entity_variant(record, SITTING, defines.direction.east)

    assert.equal(unit_number, result.unit_number)
    assert.is_true(squirrel.valid)
    assert.equal(0.25, squirrel.orientation)
  end)

  it("returns nil when the entity of the record is gone", function()
    local record, squirrel = spawn_tracked(WALKING)
    squirrel.destroy()

    assert.is_nil(variant.ensure_entity_variant(record, SITTING))
  end)

  -- runtime_test.lua covers that a panicked squirrel becomes calm.
  it("does not normalize a squirrel that is not panicked", function()
    local record, sitting = spawn_tracked(SITTING)

    variant.normalize_entity_variants()

    assert.is_true(sitting.valid)
    assert.equal(sitting, record.entity)
  end)
end)
