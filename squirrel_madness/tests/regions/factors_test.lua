-- Behavioral tests for scripts/regions/factors.lua. The factors and their
-- thresholds are written out here, because the reports, the survey and the
-- saved regions depend on them.

local factors = require("scripts.regions.factors")

local SUMMED = {
  "tree_count",
  "sapling_count",
  "nut_tree_count",
  "harvested_nut_tree_count",
  "feeder_count",
  "stocked_feeders",
  "empty_feeders",
  "recent_tree_loss",
  "recent_squirrel_deaths",
  "recent_rough_handling",
  "recent_relocations"
}

local AVERAGED = {
  "canopy_score",
  "nut_tree_bonus",
  "stocked_feeder_bonus",
  "reforestation_bonus",
  "relocation_bonus",
  "empty_feeder_penalty",
  "recent_tree_loss_penalty",
  "squirrel_death_penalty",
  "rough_handling_penalty",
  "rolling_pollution_penalty",
  "forest_health",
  "squirrel_unrest",
  "squirrel_trust",
  "habitat_pressure"
}

local DRIVERS = {
  {field = "canopy_score", driver = "dense-canopy", at = 60},
  {field = "stocked_feeder_bonus", driver = "stocked-feeders", at = 10},
  {field = "reforestation_bonus", driver = "recovering-grove", at = 4},
  {field = "relocation_bonus", driver = "relocations", at = 10},
  {field = "empty_feeder_penalty", driver = "empty-feeders", at = 6},
  {field = "recent_tree_loss_penalty", driver = "recent-tree-loss", at = 10},
  {field = "squirrel_death_penalty", driver = "squirrel-deaths", at = 10},
  {field = "rough_handling_penalty", driver = "rough-handling", at = 6},
  {field = "rolling_pollution_penalty", driver = "rolling-pollution", at = 10}
}

---@class WeightedRegion : Region
---@field weight number

-- A region in which every measured value is the same.
---@param value number
---@return WeightedRegion
local function region_with(value)
  local region = {pollution = value, instant_pollution = value}
  for _, names in ipairs({SUMMED, AVERAGED}) do
    for _, name in ipairs(names) do
      region[name] = value
    end
  end
  return region --[[@as WeightedRegion]]
end

describe("regions.factors submodule", function()
  it("fills an empty region with zeros and the bands of zero", function()
    local expected = region_with(0)
    expected.forest_health_band = "collapsed"
    expected.squirrel_unrest_band = "calm"
    expected.squirrel_trust_band = "collapsed"
    expected.habitat_pressure_band = "light"

    local region = {}
    factors.apply_defaults(region)

    assert.are.same(expected, region)
  end)

  it("keeps the values and bands that a region already has", function()
    local region = {tree_count = 12, forest_health = 85, forest_health_band = "thriving"}

    factors.apply_defaults(region)

    assert.equal(12, region.tree_count)
    assert.equal(85, region.forest_health)
    assert.equal("thriving", region.forest_health_band)
    assert.equal(0, region.sapling_count)
  end)

  it("sets the band of each result from its value", function()
    local report = {forest_health = 85, squirrel_unrest = 85, squirrel_trust = 45, habitat_pressure = 45}

    factors.set_bands(report)

    assert.equal("thriving", report.forest_health_band)
    assert.equal("crisis", report.squirrel_unrest_band)
    assert.equal("strained", report.squirrel_trust_band)
    assert.equal("disruptive", report.habitat_pressure_band)
  end)

  it("copies every factor, result and band to a report", function()
    local region = region_with(7)
    region.forest_health_band = "fragile"
    region.squirrel_unrest_band = "watchful"
    region.squirrel_trust_band = "stable"
    region.habitat_pressure_band = "severe"
    region.region_x = 3

    -- The report calls the pollution of a region its rolling pollution.
    local expected = region_with(7) ---@type table<string, number|string>
    expected.pollution = nil
    expected.rolling_pollution = 7
    expected.forest_health_band = "fragile"
    expected.squirrel_unrest_band = "watchful"
    expected.squirrel_trust_band = "stable"
    expected.habitat_pressure_band = "severe"

    local report = {}
    factors.copy_to_report(region, report)

    assert.are.same(expected, report)
  end)

  it("names a driver from its threshold on", function()
    for _, case in ipairs(DRIVERS) do
      local region = region_with(0)
      region[case.field] = case.at - 1
      assert.are.same({}, factors.drivers(region))

      region[case.field] = case.at
      assert.are.same({case.driver}, factors.drivers(region))
    end
  end)

  it("names all drivers in a fixed order", function()
    local expected = {}
    for index, case in ipairs(DRIVERS) do
      expected[index] = case.driver
    end

    assert.are.same(expected, factors.drivers(region_with(100)))
  end)

  it("adds the counts of a cluster and averages the rest by weight", function()
    local light = region_with(10)
    light.weight = 1
    local heavy = region_with(20.24)
    heavy.weight = 3

    local report = {}
    ---@param region WeightedRegion
    factors.combine({light, heavy}, function(region)
      return region.weight
    end, report)

    -- The sum is 30.24, and the weighted average is 17.68.
    local expected = {rolling_pollution = 17.7, instant_pollution = 17.7}
    for _, name in ipairs(SUMMED) do
      expected[name] = 30.2
    end
    for _, name in ipairs(AVERAGED) do
      expected[name] = 18
    end
    expected.forest_health_band = "collapsed"
    expected.squirrel_unrest_band = "calm"
    expected.squirrel_trust_band = "collapsed"
    expected.habitat_pressure_band = "light"
    assert.are.same(expected, report)
  end)
end)
