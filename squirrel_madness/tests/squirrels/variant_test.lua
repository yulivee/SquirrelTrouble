-- Behavioral tests for scripts/squirrels/variant.lua. Swaps the entity variant
-- of real squirrels and checks what the squirrel keeps, against live entities
-- and real storage.

local constants = require("scripts.constants")
local record_ops = require("scripts.squirrels.record")
local variant = require("scripts.squirrels.variant")

local ORIGIN = {x = 2400, y = 2400}
local REGION_X, REGION_Y = 18, 18

local WALKING = constants.names.squirrel
local SITTING = constants.names.squirrel_sitting

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function reset_squirrel_storage()
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_region_activity = {}
  storage.squirrel_ignored_removals = {}
end

local function destroy_test_squirrels()
  for _, entity in ipairs(surface().find_entities_filtered({
    name = constants.squirrel_entity_name_list,
    position = ORIGIN,
    radius = 16
  })) do
    entity.destroy()
  end
end

local function set_up()
  reset_squirrel_storage()
  surface().request_to_generate_chunks(ORIGIN, 1)
  surface().force_generate_chunk_requests()
  destroy_test_squirrels()
end

local function clean_up()
  destroy_test_squirrels()
  reset_squirrel_storage()
end

local function spawn(name)
  local entity = surface().create_entity({name = name, position = ORIGIN, force = "neutral"})
  assert.is_not_nil(entity)
  return entity
end

-- Call this inside a test, not in before_each: the squirrel must not get a tick to walk or turn.
local function spawn_tracked(name)
  local entity = spawn(name)
  local record = record_ops.create_record(entity, ORIGIN, REGION_X, REGION_Y, game.tick)
  assert.is_not_nil(record)
  return record, entity
end

describe("squirrels.variant swap", function()
  before_each(set_up)
  after_each(clean_up)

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
    local squirrel_id = record.squirrel_id

    local sitting = variant.ensure_entity_variant(record, SITTING)
    assert.equal(squirrel_id, record.squirrel_id)
    assert.equal(sitting, record.entity)
    assert.same({[sitting.unit_number] = squirrel_id}, storage.squirrel_entity_index)

    local walking = variant.ensure_entity_variant(record, WALKING)
    assert.equal(squirrel_id, record.squirrel_id)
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

describe("squirrels.variant ignored removals", function()
  before_each(set_up)
  after_each(clean_up)

  it("ignores the removal of a marked entity once", function()
    local squirrel = spawn(WALKING)
    storage.squirrel_ignored_removals[squirrel.unit_number] = true

    assert.is_true(variant.should_ignore_removed_entity(squirrel))
    assert.is_false(variant.should_ignore_removed_entity(squirrel))
  end)

  it("does not ignore the removal of an entity without a mark", function()
    local marked = spawn(WALKING)
    local unmarked = spawn(WALKING)
    storage.squirrel_ignored_removals[marked.unit_number] = true

    assert.is_false(variant.should_ignore_removed_entity(unmarked))
  end)
end)
