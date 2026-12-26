local constants = require("scripts.constants")
local living_trees = require("scripts.living_trees")
local math_ops = require("scripts.regions.math")
local factors = require("scripts.regions.factors")
local store = require("scripts.regions.store")
local recompute = require("scripts.regions.recompute")

local M = {}

---@param members {region_x: integer, region_y: integer}[]
local function sort_cluster_members(members)
  table.sort(members, function(left, right)
    if left.region_x ~= right.region_x then
      return left.region_x < right.region_x
    end

    return left.region_y < right.region_y
  end)
end

---@param surface LuaSurface
---@param anchor_position MapPosition
---@param tick integer?
---@return Region
local function find_cluster_seed(surface, anchor_position, tick)
  local anchor = store.position_to_region_coord(anchor_position)
  local best_region
  local best_distance
  local best_mass = -1 ---@type number

  for _, offset in ipairs(math_ops.cluster_seed_offsets()) do
    local region_x = anchor.x + offset.dx
    local region_y = anchor.y + offset.dy

    if store.region_intersects_circle(region_x, region_y, anchor_position, constants.survey_station_exact_radius) then
      local candidate = recompute.ensure_region_recomputed(
        surface,
        region_x,
        region_y,
        tick
      )

      if store.region_is_cluster_candidate(candidate) then
        local mass = living_trees.forest_mass(candidate)

        if not best_region
          or offset.distance_squared < best_distance
          or (offset.distance_squared == best_distance and mass > best_mass)
        then
          best_region = candidate
          best_distance = offset.distance_squared
          best_mass = mass
        end
      end
    end
  end

  return best_region or recompute.ensure_region_recomputed(surface, anchor.x, anchor.y, tick)
end

---@param seed_region Region
---@param anchor_region_x integer
---@param anchor_region_y integer
---@param members Region[]
---@return ClusterReport
local function aggregate_cluster_report(seed_region, anchor_region_x, anchor_region_y, members)
  local report = {
    scope = "cluster",
    anchor_region_x = anchor_region_x,
    anchor_region_y = anchor_region_y,
    seed_region_x = seed_region.region_x,
    seed_region_y = seed_region.region_y,
    region_count = #members,
    member_regions = {},
    drivers = {}
  }
  local unique_drivers = {}
  local min_region_x
  local max_region_x
  local min_region_y
  local max_region_y

  for _, region in ipairs(members) do
    report.member_regions[#report.member_regions + 1] = {
      region_x = region.region_x,
      region_y = region.region_y
    }
    min_region_x = min_region_x and math.min(min_region_x, region.region_x) or region.region_x
    max_region_x = max_region_x and math.max(max_region_x, region.region_x) or region.region_x
    min_region_y = min_region_y and math.min(min_region_y, region.region_y) or region.region_y
    max_region_y = max_region_y and math.max(max_region_y, region.region_y) or region.region_y

    for _, driver in ipairs(region.drivers or {}) do
      unique_drivers[driver] = true
    end
  end

  sort_cluster_members(report.member_regions)

  for driver in pairs(unique_drivers) do
    report.drivers[#report.drivers + 1] = driver
  end
  table.sort(report.drivers)

  factors.combine(members, store.region_cluster_weight, report)
  report.bounds = {
    min_region_x = min_region_x,
    max_region_x = max_region_x,
    min_region_y = min_region_y,
    max_region_y = max_region_y
  }

  ---@cast report ClusterReport
  return report
end

---@param surface LuaSurface
---@param anchor_position MapPosition
---@param tick integer?
---@return ClusterReport
function M.build_forest_cluster(surface, anchor_position, tick)
  local anchor = store.position_to_region_coord(anchor_position)
  local seed_region = find_cluster_seed(surface, anchor_position, tick)

  if not store.region_is_cluster_candidate(seed_region) then
    return aggregate_cluster_report(seed_region, anchor.x, anchor.y, {seed_region})
  end

  local members = {}
  local queue = {{
    region_x = seed_region.region_x,
    region_y = seed_region.region_y
  }}
  local read_index = 1
  local visited = {}

  while read_index <= #queue do
    local entry = queue[read_index]
    read_index = read_index + 1
    local key = math_ops.region_key(entry.region_x, entry.region_y)

    if not visited[key] then
      visited[key] = true

      local within_anchor_limit = math.abs(entry.region_x - anchor.x) <= constants.survey_cluster_search_radius
        and math.abs(entry.region_y - anchor.y) <= constants.survey_cluster_search_radius
      local within_station_range = store.region_intersects_circle(
        entry.region_x,
        entry.region_y,
        anchor_position,
        constants.survey_station_exact_radius
      )

      if within_anchor_limit and within_station_range then
        local region = recompute.ensure_region_recomputed(surface, entry.region_x, entry.region_y, tick)

        if store.region_is_cluster_candidate(region) then
          members[#members + 1] = region

          for _, neighbor in ipairs(math_ops.CLUSTER_NEIGHBOR_OFFSETS) do
            queue[#queue + 1] = {
              region_x = entry.region_x + neighbor[1],
              region_y = entry.region_y + neighbor[2]
            }
          end
        end
      end
    end
  end

  if #members == 0 then
    members[1] = seed_region
  end

  return aggregate_cluster_report(seed_region, anchor.x, anchor.y, members)
end

return M
