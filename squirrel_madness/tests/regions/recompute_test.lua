-- Behavioral tests for scripts/regions/recompute.lua. These target the caching
-- gate (region_needs_recompute / ensure_region_recomputed) and the time-windowed
-- event pruning + pollution sampling that recompute_region performs against a
-- real surface. Milestone 2 covers the seeding/feeder scoring math; here we pin
-- the staleness rules and the rolling-window bookkeeping that nothing else
-- exercises directly.

local recompute = require("scripts.regions.recompute")
local store = require("scripts.regions.store")
local constants = require("scripts.constants")

local SURFACE_INDEX = 1
local REGION_X, REGION_Y = 40, 40
local ORIGIN = {
  x = (REGION_X * constants.region_tile_span) + 4,
  y = (REGION_Y * constants.region_tile_span) + 4
}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("regions.recompute submodule", function()
  before_each(function()
    storage.regions = {}
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
    surface().clear_pollution()
  end)

  after_each(function()
    storage.regions = {}
    surface().clear_pollution()
  end)

  it("requires recompute for a freshly created dirty region", function()
    local region = store.get_or_create(SURFACE_INDEX, REGION_X, REGION_Y)
    assert.is_true(recompute.region_needs_recompute(region, 100))
  end)

  it("requires recompute when last_updated_tick is unset or non-positive", function()
    local region = store.get_or_create(SURFACE_INDEX, REGION_X, REGION_Y)
    region.dirty = false
    region.last_updated_tick = 0
    assert.is_true(recompute.region_needs_recompute(region, 100))
  end)

  it("skips recompute inside the update interval and forces it once stale", function()
    local region = store.get_or_create(SURFACE_INDEX, REGION_X, REGION_Y)
    region.dirty = false
    region.last_updated_tick = 1000

    -- still fresh: just before the interval elapses
    assert.is_false(recompute.region_needs_recompute(region, 1000 + constants.region_update_interval - 1))
    -- exactly at the interval it goes stale
    assert.is_true(recompute.region_needs_recompute(region, 1000 + constants.region_update_interval))
  end)

  it("recomputes and clears the dirty flag, stamping the update tick", function()
    local region = recompute.recompute_region(surface(), REGION_X, REGION_Y, 5000)
    assert.is_false(region.dirty)
    assert.equal(5000, region.last_updated_tick)
    assert.is_string(region.forest_health_band)
  end)

  it("ensure_region_recomputed returns the cached region without recomputing when fresh", function()
    local first = recompute.recompute_region(surface(), REGION_X, REGION_Y, 5000)
    first.tree_count = 999

    -- a tick within the interval keeps the (stale-but-fresh) cached values
    local cached = recompute.ensure_region_recomputed(surface(), REGION_X, REGION_Y, 5001)
    assert.equal(999, cached.tree_count)
    assert.equal(5000, cached.last_updated_tick)
  end)

  it("ensure_region_recomputed recomputes when the cache is stale", function()
    local first = recompute.recompute_region(surface(), REGION_X, REGION_Y, 5000)
    first.tree_count = 999

    local refreshed = recompute.ensure_region_recomputed(
      surface(),
      REGION_X,
      REGION_Y,
      5000 + constants.region_update_interval
    )
    -- the empty region has no real trees, so the recompute overwrites the poke
    assert.equal(0, refreshed.tree_count)
    assert.equal(5000 + constants.region_update_interval, refreshed.last_updated_tick)
  end)

  it("drops tree-loss events older than the recent window during recompute", function()
    local region = store.get_or_create(SURFACE_INDEX, REGION_X, REGION_Y)
    local window = constants.recent_tree_loss_window
    local now = window + 10000

    -- one event inside the window, one far outside it
    region.tree_loss_events = {
      {tick = now - (window - 1), amount = 2},
      {tick = now - (window + 1), amount = 5}
    }

    recompute.recompute_region(surface(), REGION_X, REGION_Y, now)

    assert.equal(1, #region.tree_loss_events)
    assert.equal(2, region.recent_tree_loss)
  end)

  it("credits a stocked steel feeder more region health than a stocked wooden feeder", function()
    ---@param feeder_name string
    ---@return number
    local function bonus_for(feeder_name)
      storage.regions = {}

      for _, existing in ipairs(surface().find_entities_filtered({
        name = constants.feeder_entity_names,
        position = ORIGIN,
        radius = 16
      })) do
        existing.destroy()
      end

      local feeder = surface().create_entity({
        name = feeder_name,
        position = ORIGIN,
        force = game.forces.player
      })

      assert.is_not_nil(feeder)

      feeder.get_inventory(defines.inventory.chest).insert({
        name = constants.names.nut,
        count = constants.stocked_feeder_threshold
      })

      local region = recompute.recompute_region(surface(), REGION_X, REGION_Y, 6000)
      local bonus = region.stocked_feeder_bonus

      feeder.destroy()

      return bonus
    end

    local wooden_bonus = bonus_for(constants.names.feeder)
    local steel_bonus = bonus_for(constants.names.steel_feeder)

    assert.equal(constants.stocked_feeder_bonus_by_name[constants.names.feeder], wooden_bonus)
    assert.equal(constants.stocked_feeder_bonus_by_name[constants.names.steel_feeder], steel_bonus)
    assert.is_true(steel_bonus > wooden_bonus)
  end)

  it("keeps a stocked feeder out of forest health while still calming squirrels", function()
    for _, existing in ipairs(surface().find_entities_filtered({
      name = constants.feeder_entity_names,
      position = ORIGIN,
      radius = 16
    })) do
      existing.destroy()
    end

    local without_feeder = recompute.recompute_region(surface(), REGION_X, REGION_Y, 6000)
    local baseline_health = without_feeder.forest_health
    local baseline_unrest = without_feeder.squirrel_unrest
    local baseline_trust = without_feeder.squirrel_trust
    local baseline_pressure = without_feeder.habitat_pressure

    local feeder = surface().create_entity({
      name = constants.names.steel_feeder,
      position = ORIGIN,
      force = game.forces.player
    })

    assert.is_not_nil(feeder)

    feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    })

    storage.regions = {}
    local with_feeder = recompute.recompute_region(surface(), REGION_X, REGION_Y, 6000)

    assert.equal(1, with_feeder.stocked_feeders)
    assert.is_true(with_feeder.stocked_feeder_bonus > 0)
    -- a feeder is a diversion tool, not forest cover
    assert.equal(baseline_health, with_feeder.forest_health)
    -- but it still changes how the squirrels read the region
    assert.is_true(with_feeder.squirrel_unrest < baseline_unrest)
    assert.is_true(with_feeder.squirrel_trust > baseline_trust)
    assert.is_true(with_feeder.habitat_pressure < baseline_pressure)

    feeder.destroy()
  end)

  it("leaves an understocked steel feeder without any tier credit", function()
    for _, existing in ipairs(surface().find_entities_filtered({
      name = constants.feeder_entity_names,
      position = ORIGIN,
      radius = 16
    })) do
      existing.destroy()
    end

    local feeder = surface().create_entity({
      name = constants.names.steel_feeder,
      position = ORIGIN,
      force = game.forces.player
    })

    assert.is_not_nil(feeder)

    feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold - 1
    })

    local region = recompute.recompute_region(surface(), REGION_X, REGION_Y, 6000)

    assert.equal(0, region.stocked_feeder_bonus)

    feeder.destroy()
  end)

  it("names squirrel deaths, rough handling and relocations as main factors", function()
    local drivers_by_event = {
      squirrel_death_events = "squirrel-deaths",
      rough_handling_events = "rough-handling",
      relocation_events = "relocations"
    }

    for event_list, driver in pairs(drivers_by_event) do
      storage.regions = {}
      local quiet = recompute.recompute_region(surface(), REGION_X, REGION_Y, 8000)
      local before = table.concat(quiet.drivers, " ")
      assert.is_nil(string.find(before, driver, 1, true))

      quiet[event_list][1] = {tick = 8000, amount = 1}
      local after = table.concat(recompute.recompute_region(surface(), REGION_X, REGION_Y, 8001).drivers, " ")
      assert.is_not_nil(string.find(after, driver, 1, true))
    end
  end)

  it("ties squirrel trust to standing canopy rather than only to felling events", function()
    local planted = {}

    for index = 1, 16 do
      local tree = surface().create_entity({
        name = "tree-05",
        position = {x = ORIGIN.x + (index * 2), y = ORIGIN.y + 6},
        force = "neutral"
      })

      if tree then
        planted[#planted + 1] = tree
      end
    end

    assert.is_true(#planted > 0)

    storage.regions = {}
    local forested = recompute.recompute_region(surface(), REGION_X, REGION_Y, 7000)
    local forested_trust = forested.squirrel_trust
    local forested_canopy = forested.canopy_score

    assert.is_true(forested_canopy > 0)

    -- remove the trees without raising a mined event, so no tree-loss penalty is recorded, and
    -- recompute far enough ahead that any event would have decayed anyway
    for _, tree in ipairs(planted) do
      tree.destroy()
    end

    storage.regions = {}
    local bare = recompute.recompute_region(
      surface(),
      REGION_X,
      REGION_Y,
      7000 + constants.recent_tree_loss_window + 1
    )

    assert.equal(0, bare.recent_tree_loss)
    assert.equal(0, bare.recent_tree_loss_penalty)
    assert.is_true(bare.canopy_score < forested_canopy)
    -- no tree, no home: trust stays lower because the habitat is gone, not because of a recent event
    assert.is_true(bare.squirrel_trust < forested_trust)
  end)

  it("caps the rolling pollution sample buffer at the configured limit", function()
    local region = store.get_or_create(SURFACE_INDEX, REGION_X, REGION_Y)
    local limit = constants.pollution_sample_limit

    for index = 1, limit + 5 do
      region.dirty = true
      recompute.recompute_region(surface(), REGION_X, REGION_Y, index * constants.region_update_interval)
    end

    assert.equal(limit, #region.pollution_samples)
  end)

  it("keeps the pollution history when a region changes often in a short time", function()
    surface().clear_pollution()
    surface().pollute(ORIGIN, 3000)
    local polluted = recompute.recompute_region(surface(), REGION_X, REGION_Y, 9000)
    local pollution = polluted.pollution
    assert.is_true(pollution > 0)

    -- for example, the engineer fells one tree after another
    surface().clear_pollution()
    local region
    for tick = 9001, 9000 + constants.region_update_interval - 1, 20 do
      region = recompute.recompute_region(surface(), REGION_X, REGION_Y, tick)
    end
    assert.equal(pollution, region.pollution)
    assert.equal(0, region.instant_pollution)

    region = recompute.recompute_region(surface(), REGION_X, REGION_Y, 9000 + constants.region_update_interval)
    assert.is_true(region.pollution < pollution)
  end)
end)
