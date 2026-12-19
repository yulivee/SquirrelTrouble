-- Behavioral tests for scripts/regions/debug.lua: the forced recompute
-- (reached through the remote debug interface) and the raw region record
-- (called directly). Gameplay code reads regions only through the two report
-- functions.

local regions = require("scripts.regions.module")
local regions_debug = require("scripts.regions.debug")
local store = require("scripts.regions.store")
local constants = require("scripts.constants")

local SPAN = constants.region_tile_span
local REGION_X, REGION_Y = 31, 30
local POSITION = {
  x = (REGION_X * SPAN) + 8,
  y = (REGION_Y * SPAN) + 8
}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("regions debug interface", function()
  before_each(function()
    storage.regions = {}
    surface().request_to_generate_chunks(POSITION, 2)
    surface().force_generate_chunk_requests()
  end)

  after_each(function()
    storage.regions = {}
  end)

  it("returns the raw region record with its event lists", function()
    regions.note_tree_loss(surface().index, POSITION, 2, 500)

    local region = regions_debug.get_raw_region_at_position(surface(), POSITION)

    assert.equal(REGION_X, region.region_x)
    assert.equal(1, #region.tree_loss_events)
    assert.equal(2, region.tree_loss_events[1].amount)
    assert.is_true(region.dirty)
  end)

  it("forces a recompute of a clean region", function()
    local region = store.get_or_create(surface().index, REGION_X, REGION_Y)
    region.dirty = false
    region.last_updated_tick = game.tick
    region.forest_health = -1

    local report = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, POSITION.x, POSITION.y)

    -- a clean, current region would be skipped by a fresh read; the forced
    -- recompute overwrites the planted value anyway
    assert.is_true(report.forest_health >= 0)
    assert.equal(game.tick, report.last_updated_tick)
  end)
end)
