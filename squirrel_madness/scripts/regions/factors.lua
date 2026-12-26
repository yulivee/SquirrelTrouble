-- Everything a region measures, listed once. The default value, the region
-- report, the cluster report and the main factors in the survey all follow from
-- these lists. How the factors change health, unrest, trust and pressure is in
-- recompute.lua.

local math_ops = require("scripts.regions.math")

local factors = {}

-- What a stored region (see store.lua) and its reports have in common. The type checks
-- cannot read the lists below, so a new entry there needs a field here too.
---@class RegionFactors
---@field tree_count number
---@field sapling_count number
---@field nut_tree_count number
---@field harvested_nut_tree_count number
---@field feeder_count number
---@field stocked_feeders number
---@field empty_feeders number
---@field recent_tree_loss number
---@field recent_squirrel_deaths number
---@field recent_rough_handling number
---@field recent_relocations number
---@field instant_pollution number
---@field canopy_score number
---@field nut_tree_bonus number
---@field stocked_feeder_bonus number
---@field reforestation_bonus number
---@field relocation_bonus number
---@field empty_feeder_penalty number
---@field recent_tree_loss_penalty number
---@field squirrel_death_penalty number
---@field rough_handling_penalty number
---@field rolling_pollution_penalty number
---@field forest_health number
---@field forest_health_band string
---@field squirrel_unrest number
---@field squirrel_unrest_band string
---@field squirrel_trust number
---@field squirrel_trust_band string
---@field habitat_pressure number
---@field habitat_pressure_band string
---@field drivers string[]

-- What the region report and the cluster report have in common.
---@class RegionReportBase : RegionFactors
---@field rolling_pollution number

---@class RegionReport : RegionReportBase
---@field surface_index integer
---@field region_x integer
---@field region_y integer
---@field recent_tree_loss_window_ticks integer
---@field recent_conflict_window_ticks integer
---@field last_updated_tick integer

-- A region that a cluster report sums up.
---@class ClusterMember
---@field region_x integer
---@field region_y integer

---@class ClusterReport : RegionReportBase
---@field scope "cluster"
---@field anchor_region_x integer
---@field anchor_region_y integer
---@field seed_region_x integer
---@field seed_region_y integer
---@field region_count integer
---@field member_regions ClusterMember[]
---@field bounds {min_region_x: integer, max_region_x: integer, min_region_y: integer, max_region_y: integer}

-- name         field of the region
-- report_name  field of the reports, if it differs from name
-- cluster      "sum" adds the regions of a cluster; "average" weights each
--              region by its forest mass
-- tenths       round the average to tenths instead of whole numbers
-- driver       the survey names this driver when the value is at least driver_at
---@class RegionFactor
---@field name string
---@field report_name string?
---@field cluster "sum"|"average"
---@field tenths boolean?
---@field driver string?
---@field driver_at number?

---@type RegionFactor[]
factors.list = {
  {name = "tree_count", cluster = "sum"},
  {name = "sapling_count", cluster = "sum"},
  {name = "nut_tree_count", cluster = "sum"},
  {name = "harvested_nut_tree_count", cluster = "sum"},
  {name = "feeder_count", cluster = "sum"},
  {name = "stocked_feeders", cluster = "sum"},
  {name = "empty_feeders", cluster = "sum"},
  {name = "recent_tree_loss", cluster = "sum"},
  {name = "recent_squirrel_deaths", cluster = "sum"},
  {name = "recent_rough_handling", cluster = "sum"},
  {name = "recent_relocations", cluster = "sum"},
  {name = "pollution", report_name = "rolling_pollution", cluster = "average", tenths = true},
  {name = "instant_pollution", cluster = "average", tenths = true},
  {name = "canopy_score", cluster = "average", driver = "dense-canopy", driver_at = 60},
  {name = "nut_tree_bonus", cluster = "average"},
  {name = "stocked_feeder_bonus", cluster = "average", driver = "stocked-feeders", driver_at = 10},
  {name = "reforestation_bonus", cluster = "average", driver = "recovering-grove", driver_at = 4},
  {name = "relocation_bonus", cluster = "average", driver = "relocations", driver_at = 10},
  {name = "empty_feeder_penalty", cluster = "average", driver = "empty-feeders", driver_at = 6},
  {name = "recent_tree_loss_penalty", cluster = "average", driver = "recent-tree-loss", driver_at = 10},
  {name = "squirrel_death_penalty", cluster = "average", driver = "squirrel-deaths", driver_at = 10},
  {name = "rough_handling_penalty", cluster = "average", driver = "rough-handling", driver_at = 6},
  {name = "rolling_pollution_penalty", cluster = "average", driver = "rolling-pollution", driver_at = 10}
}

-- The four results that the factors lead to. A cluster averages them, and each
-- has a band, stored as <name>_band.
---@type {name: string, band: fun(value: number): string}[]
factors.results = {
  {name = "forest_health", band = math_ops.positive_band},
  {name = "squirrel_unrest", band = math_ops.unrest_band},
  {name = "squirrel_trust", band = math_ops.positive_band},
  {name = "habitat_pressure", band = math_ops.pressure_band}
}

---@param region table
function factors.apply_defaults(region)
  for _, factor in ipairs(factors.list) do
    region[factor.name] = region[factor.name] or 0
  end
  for _, result in ipairs(factors.results) do
    region[result.name] = region[result.name] or 0
    region[result.name .. "_band"] = region[result.name .. "_band"] or result.band(0)
  end
end

---@param report {forest_health: number, squirrel_unrest: number, squirrel_trust: number, habitat_pressure: number}
function factors.set_bands(report)
  for _, result in ipairs(factors.results) do
    report[result.name .. "_band"] = result.band(report[result.name])
  end
end

---@param region Region
---@param report table
function factors.copy_to_report(region, report)
  for _, factor in ipairs(factors.list) do
    report[factor.report_name or factor.name] = region[factor.name]
  end
  for _, result in ipairs(factors.results) do
    report[result.name] = region[result.name]
    report[result.name .. "_band"] = region[result.name .. "_band"]
  end
end

---@param region Region
---@return string[]
function factors.drivers(region)
  local drivers = {}
  for _, factor in ipairs(factors.list) do
    if factor.driver and region[factor.name] >= factor.driver_at then
      drivers[#drivers + 1] = factor.driver
    end
  end
  return drivers
end

-- Combines the regions of a cluster into report. weight_of(region) is at least 1.
---@param members Region[]
---@param weight_of fun(region: Region): number
---@param report table
function factors.combine(members, weight_of, report)
  local total_weight = 0 ---@type number
  for _, region in ipairs(members) do
    total_weight = total_weight + weight_of(region)
  end

  ---@param name string?
  ---@return number
  local function sum(name)
    local total = 0
    for _, region in ipairs(members) do
      total = total + region[name]
    end
    return math_ops.round_tenths(total)
  end

  ---@param name string?
  ---@param round fun(value: number): number
  ---@return number
  local function average(name, round)
    local total = 0 ---@type number
    for _, region in ipairs(members) do
      total = total + (region[name] * weight_of(region))
    end
    return round(total / total_weight)
  end

  for _, factor in ipairs(factors.list) do
    local value
    if factor.cluster == "sum" then
      value = sum(factor.name)
    else
      value = average(factor.name, factor.tenths and math_ops.round_tenths or math_ops.round)
    end
    report[factor.report_name or factor.name] = value
  end
  for _, result in ipairs(factors.results) do
    report[result.name] = average(result.name, math_ops.round)
  end
  factors.set_bands(report)
end

return factors
