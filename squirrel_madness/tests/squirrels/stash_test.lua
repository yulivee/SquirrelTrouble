-- Behavioral tests for scripts/squirrels/stash.lua. Exercises the
-- real stash bookkeeping
-- against live stash entities, inventories and storage so the ongoing
-- decomposition of the squirrel runtime cannot silently change stash behavior.

local constants = require("scripts.constants")
local stash = require("scripts.squirrels.stash")

local REGION_X, REGION_Y = 5, 5
local ORIGIN = {x = 300, y = 300}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function reset_stash_storage()
  storage.squirrel_stashes = {}
  storage.squirrel_stashes_by_region = {}
  storage.squirrel_stash_target_counts = {}
  storage.next_squirrel_stash_id = 1
end

local function destroy_test_stashes()
  for _, entity in ipairs(surface().find_entities_filtered({name = constants.names.stash})) do
    if entity.valid then
      entity.destroy()
    end
  end
end

describe("squirrels.stash submodule", function()
  before_each(function()
    reset_stash_storage()
    -- ensure_stash places via can_place_entity / find_non_colliding_position,
    -- which require generated chunks around the stash origin.
    surface().request_to_generate_chunks(ORIGIN, 1)
    surface().force_generate_chunk_requests()
    destroy_test_stashes()
  end)

  after_each(function()
    destroy_test_stashes()
    reset_stash_storage()
  end)

  ---@param position MapPosition?
  ---@return LuaEntity
  local function new_stash_entity(position)
    local entity = surface().create_entity({
      name = constants.names.stash,
      position = position or ORIGIN,
      force = "neutral"
    })
    assert.is_not_nil(entity)
    ---@cast entity -?
    return entity
  end

  it("registers a stash and lists it for its region", function()
    local entity = new_stash_entity()
    local stash_id = stash.register_stash(entity, REGION_X, REGION_Y)

    assert.is_number(stash_id)
    local matches = stash.available_region_stashes(surface().index, REGION_X, REGION_Y)
    assert.equal(1, #matches)
    assert.equal(stash_id, matches[1].stash_id)
  end)

  it("tracks stash target counts as records claim and release stashes", function()
    local record = ({}) --[[@as SquirrelRecord]]
    stash.set_record_stash(record, 7)
    assert.equal(7, record.stash_id)
    assert.equal(1, storage.squirrel_stash_target_counts[7])

    stash.set_record_stash(record, 9)
    assert.equal(9, record.stash_id)
    assert.is_nil(storage.squirrel_stash_target_counts[7])
    assert.equal(1, storage.squirrel_stash_target_counts[9])

    stash.set_record_stash(record, nil)
    assert.is_nil(record.stash_id)
    assert.is_nil(storage.squirrel_stash_target_counts[9])
  end)

  it("creates a new stash when a squirrel has none in range", function()
    local record = ({
      surface_index = surface().index,
      region_x = REGION_X,
      region_y = REGION_Y,
      home_position = ORIGIN
    }) --[[@as SquirrelRecord]]

    local entity = stash.ensure_stash(record, {name = constants.names.nut, count = 1}, ORIGIN)

    assert.is_not_nil(entity)
    assert.equal(constants.names.stash, entity.name)
    assert.is_number(record.stash_id)
    assert.equal(1, #stash.available_region_stashes(surface().index, REGION_X, REGION_Y))
  end)

  it("reuses an existing acceptable stash in the region", function()
    local existing = new_stash_entity()
    local existing_id = stash.register_stash(existing, REGION_X, REGION_Y)
    local record = ({
      surface_index = surface().index,
      region_x = REGION_X,
      region_y = REGION_Y,
      home_position = ORIGIN
    }) --[[@as SquirrelRecord]]

    local entity = stash.ensure_stash(record, {name = constants.names.nut, count = 1}, ORIGIN)

    assert.equal(existing.unit_number, entity.unit_number)
    assert.equal(existing_id, record.stash_id)
  end)

  it("reports whether a stash can accept an item stack", function()
    local entity = new_stash_entity()
    local stack = {name = constants.names.nut, count = 1}

    assert.is_true(stash.stash_can_accept(entity, stack))

    local inventory = entity.get_inventory(defines.inventory.chest)
    inventory.set_bar(1)
    assert.is_falsy(stash.stash_can_accept(entity, stack))
  end)

  it("totals the items held in an inventory", function()
    local entity = new_stash_entity()
    local inventory = entity.get_inventory(defines.inventory.chest)
    inventory.insert({name = constants.names.nut, count = 12})

    assert.equal(12, stash.inventory_total_count(inventory))
  end)

  ---@param position MapPosition
  ---@return integer
  local function trees_south_of(position)
    return surface().count_entities_filtered({
      type = "tree",
      area = {
        left_top = {
          x = position.x - constants.squirrel_stash_occlusion_width,
          y = position.y --[[@as number]]
        },
        right_bottom = {
          x = position.x + constants.squirrel_stash_occlusion_width,
          y = position.y + constants.squirrel_stash_occlusion_reach
        }
      }
    })
  end

  local function clear_test_trees()
    for _, tree in ipairs(surface().find_entities_filtered({
      type = "tree",
      position = ORIGIN,
      radius = 24
    })) do
      tree.destroy()
    end
  end

  it("moves a stash out from behind a tree canopy", function()
    clear_test_trees()

    -- a trunk just south of the origin: nothing collides, but its canopy draws over the origin
    local tree = surface().create_entity({
      name = "tree-01",
      position = {x = ORIGIN.x, y = ORIGIN.y + 2},
      force = "neutral"
    })

    assert.is_not_nil(tree)
    assert.is_true(trees_south_of(ORIGIN) > 0)

    local chosen = stash.find_stash_position(surface(), ORIGIN)

    assert.is_not_nil(chosen)
    ---@cast chosen -?
    -- the chosen spot must not itself be in a canopy shadow
    assert.equal(0, trees_south_of(chosen))
    -- and it must still be a legal placement near the origin
    assert.is_true(surface().can_place_entity({
      name = constants.names.stash,
      position = chosen --[[@as MapPosition]],
      force = "neutral"
    }))

    clear_test_trees()
  end)

  it("still returns a position when every nearby spot is under canopy", function()
    clear_test_trees()

    -- Grid the area with trunks spaced widely enough that gaps remain placeable, but close enough
    -- that every gap sits in some trunk's canopy shadow. Packing them tighter would instead test the
    -- unrelated "no room at all" case, where there is genuinely nowhere to put a stash.
    local planted = 0
    for offset_x = -12, 12, 3 do
      for offset_y = -12, 12, 3 do
        local tree = surface().create_entity({
          name = "tree-01",
          position = {x = ORIGIN.x + offset_x, y = ORIGIN.y + offset_y},
          force = "neutral"
        })

        if tree then
          planted = planted + 1
        end
      end
    end

    assert.is_true(planted > 0)

    -- a hidden stash still beats losing the squirrel's hoard
    local chosen = stash.find_stash_position(surface(), ORIGIN)

    assert.is_not_nil(chosen)
    assert.is_true(surface().can_place_entity({
      name = constants.names.stash,
      position = chosen --[[@as MapPosition]],
      force = "neutral"
    }))

    clear_test_trees()
  end)

  it("destroys empty untargeted stashes and prunes stale references", function()
    local empty = new_stash_entity({x = ORIGIN.x, y = ORIGIN.y})
    local empty_id = stash.register_stash(empty, REGION_X, REGION_Y)

    local stocked = new_stash_entity({x = ORIGIN.x + 4, y = ORIGIN.y})
    local stocked_id = stash.register_stash(stocked, REGION_X, REGION_Y)
    stocked.get_inventory(defines.inventory.chest).insert({name = constants.names.nut, count = 3})

    local destroyed = stash.cleanup_empty_stashes(surface().index)

    assert.equal(1, destroyed)
    assert.is_nil(storage.squirrel_stashes[surface().index][empty_id])
    assert.is_not_nil(storage.squirrel_stashes[surface().index][stocked_id])
  end)
end)
