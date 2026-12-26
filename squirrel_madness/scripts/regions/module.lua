local constants = require("scripts.constants")
local factors = require("scripts.regions.factors")
local store = require("scripts.regions.store")
local recompute = require("scripts.regions.recompute")
local cluster = require("scripts.regions.cluster")
local queue = require("scripts.regions.queue")

local regions = {}

regions.position_to_region_coord = store.position_to_region_coord
regions.region_area = store.region_area

---@class RegionReportOptions
---@field fresh boolean? recompute the region first when it needs it
---@field tick integer?

---@param region Region
---@return RegionReport
function regions.serialize(region)
  local report = {
    surface_index = region.surface_index,
    region_x = region.region_x,
    region_y = region.region_y,
    recent_tree_loss_window_ticks = constants.recent_tree_loss_window,
    recent_conflict_window_ticks = constants.squirrel_conflict_window,
    last_updated_tick = region.last_updated_tick,
    drivers = region.drivers
  }
  factors.copy_to_report(region, report)
  ---@cast report RegionReport
  return report
end

---@param surface_index integer
---@param position MapPosition
---@param amount number?
---@param tick integer?
---@return Region
function regions.note_tree_loss(surface_index, position, amount, tick)
  local coord = store.position_to_region_coord(position)
  local region = store.get_or_create(surface_index, coord.x, coord.y)
  region.tree_loss_events[#region.tree_loss_events + 1] = {
    tick = tick or game.tick,
    amount = amount or 1
  }
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, tick)
  return region
end

---@param surface_index integer
---@param position MapPosition
---@param field_name "squirrel_death_events"|"rough_handling_events"|"relocation_events"
---@param amount number?
---@param tick integer?
---@return Region
local function note_recent_region_event(surface_index, position, field_name, amount, tick)
  local coord = store.position_to_region_coord(position)
  local region = store.get_or_create(surface_index, coord.x, coord.y)
  region[field_name][#region[field_name] + 1] = {
    tick = tick or game.tick,
    amount = amount or 1
  }
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, tick)
  return region
end

---@param surface_index integer
---@param position MapPosition
---@param amount number?
---@param tick integer?
---@return Region
function regions.note_squirrel_death(surface_index, position, amount, tick)
  return note_recent_region_event(surface_index, position, "squirrel_death_events", amount, tick)
end

---@param surface_index integer
---@param position MapPosition
---@param amount number?
---@param tick integer?
---@return Region
function regions.note_rough_handling(surface_index, position, amount, tick)
  return note_recent_region_event(surface_index, position, "rough_handling_events", amount, tick)
end

-- Records a relocation in the origin region at position. When
-- destination_position is given, the destination region is queued for a
-- refresh too (if it needs one); the event itself counts for the origin only.
---@param surface_index integer
---@param position MapPosition
---@param amount number?
---@param tick integer?
---@param destination_position MapPosition?
---@return Region
function regions.note_successful_relocation(surface_index, position, amount, tick, destination_position)
  local region = note_recent_region_event(surface_index, position, "relocation_events", amount, tick)
  if destination_position then
    queue.enqueue_if_active(surface_index, destination_position, tick)
  end
  return region
end

---@param surface_index integer
---@param position MapPosition
---@return Region
function regions.mark_dirty(surface_index, position)
  local coord = store.position_to_region_coord(position)
  local region = store.get_or_create(surface_index, coord.x, coord.y)
  region.dirty = true
  queue.enqueue_if_active(surface_index, position, game.tick)
  return region
end

-- A recompute removes old events too, but only regions near a player are recomputed.
-- The first event of a list is the oldest, so a list with a recent first event needs no call. This check runs
-- for every region, so it stands directly in the loop. A region from an old save can lack a list.
---@param tick integer
function regions.forget_expired_events(tick)
  local tree_loss_window = constants.recent_tree_loss_window
  local conflict_window = constants.squirrel_conflict_window
  local tree_loss_cutoff = tick - tree_loss_window
  local conflict_cutoff = tick - conflict_window

  for _, surface_regions in pairs(storage.regions) do
    for _, region in pairs(surface_regions) do
      local events = region.tree_loss_events ---@type RegionEvent[]?
      if events and events[1] and events[1].tick < tree_loss_cutoff then
        recompute.prune_recent_events(events, tick, tree_loss_window)
      end

      events = region.squirrel_death_events
      if events and events[1] and events[1].tick < conflict_cutoff then
        recompute.prune_recent_events(events, tick, conflict_window)
      end

      events = region.rough_handling_events
      if events and events[1] and events[1].tick < conflict_cutoff then
        recompute.prune_recent_events(events, tick, conflict_window)
      end

      events = region.relocation_events
      if events and events[1] and events[1].tick < conflict_cutoff then
        recompute.prune_recent_events(events, tick, conflict_window)
      end
    end
  end
end

-- Called from the runtime tick dispatcher: recomputes up to limit queued regions.
---@param limit integer?
---@param tick integer?
---@return {processed: integer, queued: integer}
function regions.process_queue(limit, tick)
  return queue.process(limit, tick)
end

-- Queues the regions around each connected player. force re-queues even when
-- the player stayed in the same region.
---@param force boolean?
---@return integer
function regions.refresh_active_regions(force)
  return queue.refresh(force)
end

-- Returns the region report at a region coordinate. The report is the cached
-- one by default; pass options.fresh = true to recompute the region first when
-- it needs it (dirty, never computed, or stale at options.tick).
---@param surface LuaSurface
---@param region_x integer
---@param region_y integer
---@param options RegionReportOptions?
---@return RegionReport
function regions.get_region_report_by_coord(surface, region_x, region_y, options)
  if options and options.fresh then
    return regions.serialize(recompute.ensure_region_recomputed(surface, region_x, region_y, options.tick or game.tick))
  end

  return regions.serialize(store.get_or_create(surface.index, region_x, region_y))
end

-- Returns the region report at a map position. Same options as
-- get_region_report_by_coord.
---@param surface LuaSurface
---@param position MapPosition
---@param options RegionReportOptions?
---@return RegionReport
function regions.get_region_report_at_position(surface, position, options)
  local coord = store.position_to_region_coord(position)
  return regions.get_region_report_by_coord(surface, coord.x, coord.y, options)
end

-- The forest cluster report is a separate report: it spans the connected
-- forest around position, not one region.
---@param surface LuaSurface
---@param position MapPosition
---@param tick integer?
---@return ClusterReport
function regions.get_forest_cluster_report_at_position(surface, position, tick)
  return cluster.build_forest_cluster(surface, position, tick)
end

return regions
