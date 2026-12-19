local constants = require("scripts.constants")
local store = require("scripts.regions.store")
local recompute = require("scripts.regions.recompute")
local cluster = require("scripts.regions.cluster")
local queue = require("scripts.regions.queue")

local get_or_create = store.get_or_create
local position_to_region_coord = store.position_to_region_coord
local ensure_region_recomputed = recompute.ensure_region_recomputed
local build_forest_cluster = cluster.build_forest_cluster

local regions = {}

regions.position_to_region_coord = position_to_region_coord
regions.region_area = store.region_area

function regions.serialize(region)
  return {
    surface_index = region.surface_index,
    region_x = region.region_x,
    region_y = region.region_y,
    forest_health = region.forest_health,
    squirrel_unrest = region.squirrel_unrest,
    squirrel_trust = region.squirrel_trust,
    habitat_pressure = region.habitat_pressure,
    tree_count = region.tree_count,
    sapling_count = region.sapling_count,
    nut_tree_count = region.nut_tree_count,
    harvested_nut_tree_count = region.harvested_nut_tree_count,
    feeder_count = region.feeder_count,
    stocked_feeders = region.stocked_feeders,
    empty_feeders = region.empty_feeders,
    recent_tree_loss = region.recent_tree_loss,
    recent_squirrel_deaths = region.recent_squirrel_deaths,
    recent_rough_handling = region.recent_rough_handling,
    recent_relocations = region.recent_relocations,
    recent_tree_loss_window_ticks = constants.recent_tree_loss_window,
    recent_conflict_window_ticks = constants.squirrel_conflict_window,
    rolling_pollution = region.pollution,
    instant_pollution = region.instant_pollution,
    last_updated_tick = region.last_updated_tick,
    forest_health_band = region.forest_health_band,
    squirrel_unrest_band = region.squirrel_unrest_band,
    squirrel_trust_band = region.squirrel_trust_band,
    habitat_pressure_band = region.habitat_pressure_band,
    canopy_score = region.canopy_score,
    nut_tree_bonus = region.nut_tree_bonus,
    stocked_feeder_bonus = region.stocked_feeder_bonus,
    reforestation_bonus = region.reforestation_bonus,
    relocation_bonus = region.relocation_bonus,
    empty_feeder_penalty = region.empty_feeder_penalty,
    recent_tree_loss_penalty = region.recent_tree_loss_penalty,
    squirrel_death_penalty = region.squirrel_death_penalty,
    rough_handling_penalty = region.rough_handling_penalty,
    rolling_pollution_penalty = region.rolling_pollution_penalty,
    drivers = region.drivers
  }
end

function regions.note_tree_loss(surface_index, position, amount, tick)
  local coord = position_to_region_coord(position)
  local region = get_or_create(surface_index, coord.x, coord.y)
  region.tree_loss_events[#region.tree_loss_events + 1] = {
    tick = tick or game.tick,
    amount = amount or 1
  }
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, tick)
  return region
end

local function note_recent_region_event(surface_index, position, field_name, amount, tick)
  local coord = position_to_region_coord(position)
  local region = get_or_create(surface_index, coord.x, coord.y)
  region[field_name][#region[field_name] + 1] = {
    tick = tick or game.tick,
    amount = amount or 1
  }
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, tick)
  return region
end

function regions.note_squirrel_death(surface_index, position, amount, tick)
  return note_recent_region_event(surface_index, position, "squirrel_death_events", amount, tick)
end

function regions.note_rough_handling(surface_index, position, amount, tick)
  return note_recent_region_event(surface_index, position, "rough_handling_events", amount, tick)
end

-- Records a relocation in the origin region at position. When
-- destination_position is given, the destination region is queued for a
-- refresh too (if it needs one); the event itself counts for the origin only.
function regions.note_successful_relocation(surface_index, position, amount, tick, destination_position)
  local region = note_recent_region_event(surface_index, position, "relocation_events", amount, tick)
  if destination_position then
    queue.enqueue_if_active(surface_index, destination_position, tick)
  end
  return region
end

function regions.mark_dirty(surface_index, position)
  local coord = position_to_region_coord(position)
  local region = get_or_create(surface_index, coord.x, coord.y)
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, game.tick)
  return region
end

-- Called from the runtime tick dispatcher: recomputes up to limit queued regions.
function regions.process_queue(limit, tick)
  return queue.process(limit, tick)
end

-- Queues the regions around each connected player. force re-queues even when
-- the player stayed in the same region.
function regions.refresh_active_regions(force)
  return queue.refresh(force)
end

-- Returns the region report at a region coordinate. The report is the cached
-- one by default; pass options.fresh = true to recompute the region first when
-- it needs it (dirty, never computed, or stale at options.tick).
function regions.get_region_report_by_coord(surface, region_x, region_y, options)
  if options and options.fresh then
    return regions.serialize(ensure_region_recomputed(surface, region_x, region_y, options.tick or game.tick))
  end

  return regions.serialize(get_or_create(surface.index, region_x, region_y))
end

-- Returns the region report at a map position. Same options as
-- get_region_report_by_coord.
function regions.get_region_report_at_position(surface, position, options)
  local coord = position_to_region_coord(position)
  return regions.get_region_report_by_coord(surface, coord.x, coord.y, options)
end

-- The forest cluster report is a separate report: it spans the connected
-- forest around position, not one region.
function regions.get_forest_cluster_report_at_position(surface, position, tick)
  return build_forest_cluster(surface, position, tick)
end

return regions
