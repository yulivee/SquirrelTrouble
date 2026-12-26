local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local habitat = require("scripts.habitat.module")
local incidents = require("scripts.incidents.module")
local regions = require("scripts.regions.module")
local regions_debug = require("scripts.regions.debug")
local relocation = require("scripts.relocation")
local retaliation = require("scripts.retaliation.module")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")
local storage_lib = require("scripts.storage")

local module = {}

---@class DebugDeps
---@field find_squirrel_at_position fun(surface: LuaSurface, position: MapPosition): LuaEntity?

---@param deps DebugDeps
function module.install(deps)
  if remote.interfaces[constants.mod_name] then
    return
  end

  remote.add_interface(constants.mod_name, {
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return RegionReport?
    get_region_at_position = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      return regions.get_region_report_at_position(surface, {x = x, y = y}, {fresh = true})
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@param selected_x number?
    ---@param selected_y number?
    ---@return {mode: string, source: string?, anchor_position: MapPosition.struct, station_powered: boolean}?
    debug_resolve_survey = function(surface_index, x, y, selected_x, selected_y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      local selected_entity
      if selected_x ~= nil and selected_y ~= nil then
        selected_entity = surface.find_entity(constants.names.survey_station, {x = selected_x, y = selected_y})
      end

      local result = selection.survey.resolve_request(game.forces["player"], surface, {x = x, y = y}, selected_entity)
      return {
        mode = result.mode,
        source = result.source,
        anchor_position = {
          x = result.anchor_position.x,
          y = result.anchor_position.y
        } --[[@as MapPosition.struct]],
        station_powered = selection.survey.is_powered_station(result.station) or false
      }
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return {energy: number, powered: boolean?}?
    debug_get_survey_station_state = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      local station = surface.find_entity(constants.names.survey_station, {x = x, y = y})
      if not station then
        return nil
      end

      return {
        energy = station.energy,
        powered = selection.survey.is_powered_station(station)
      }
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return ClusterReport?
    debug_get_survey_cluster = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      return regions.get_forest_cluster_report_at_position(surface, {x = x, y = y}, game.tick)
    end,
    ---@param player_index integer
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return SurveySelectionState?
    debug_show_survey_overlay = function(player_index, surface_index, x, y)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      local surface = game.surfaces[surface_index]
      if not (player and surface) then
        return nil
      end

      local station = surface.find_entity(constants.names.survey_station, {x = x, y = y})
      if not station then
        return nil
      end

      return selection.survey.show(player, station, game.tick)
    end,
    ---@param player_index integer
    ---@return SurveySelectionState?
    debug_get_survey_overlay_state = function(player_index)
      storage_lib.ensure()
      return selection.survey.state(player_index)
    end,
    ---@param player_index integer
    ---@return SurveySelectionState?
    debug_get_survey_panel_state = function(player_index)
      storage_lib.ensure()
      return selection.survey.state(player_index)
    end,
    ---@param player_index integer
    ---@return boolean
    debug_clear_survey_overlay = function(player_index)
      storage_lib.ensure()
      return selection.survey.clear(player_index)
    end,
    ---@param player_index integer
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return SquirrelSelectionState?
    debug_show_squirrel_overlay = function(player_index, surface_index, x, y)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      local surface = game.surfaces[surface_index]
      if not (player and surface) then
        return nil
      end

      local squirrel = surface.find_entities_filtered({
        position = {x = x, y = y},
        name = constants.squirrel_entity_name_list,
        limit = 1
      })[1]
      if not squirrel then
        return nil
      end

      if not constants.debug_squirrel_selection_overlay then
        return nil
      end

      return selection.squirrel.show(player, squirrel, game.tick)
    end,
    ---@param player_index integer
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return SquirrelSelectionState?
    debug_show_squirrel_panel = function(player_index, surface_index, x, y)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      local surface = game.surfaces[surface_index]
      if not (player and surface) then
        return nil
      end

      local squirrel = surface.find_entities_filtered({
        position = {x = x, y = y},
        name = constants.squirrel_entity_name_list,
        limit = 1
      })[1]
      if not squirrel then
        return nil
      end

      return selection.squirrel.show(player, squirrel, game.tick)
    end,
    ---@param player_index integer
    ---@return SquirrelSelectionState?
    debug_get_squirrel_panel_state = function(player_index)
      storage_lib.ensure()
      return selection.squirrel.state(player_index)
    end,
    ---@param player_index integer
    ---@return SquirrelSelectionState?
    debug_get_squirrel_overlay_state = function(player_index)
      storage_lib.ensure()
      local state = selection.squirrel.state(player_index)
      return state and state.render_count > 0 and state or nil
    end,
    ---@param player_index integer
    ---@return boolean
    debug_clear_squirrel_overlay = function(player_index)
      storage_lib.ensure()
      return selection.squirrel.clear(player_index)
    end,
    ---@param surface_index integer?
    ---@return integer
    debug_sync_feeders = function(surface_index)
      storage_lib.ensure()
      feeders.rebuild_tracking(surface_index)
      return feeders.sync_registered(surface_index)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return FeederDebugState?
    debug_get_feeder_state = function(surface_index, x, y)
      storage_lib.ensure()
      return feeders.debug_state(surface_index, {x = x, y = y})
    end,
    ---@param player_index integer
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return FeederSelectionState?
    debug_show_feeder_overlay = function(player_index, surface_index, x, y)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      local surface = game.surfaces[surface_index]
      if not (player and surface) then
        return nil
      end

      local feeder = surface.find_entities_filtered({
        position = {x = x, y = y},
        name = constants.feeder_entity_names,
        limit = 1
      })[1]
      if not feeder then
        return nil
      end

      return selection.feeder.show(player, feeder, game.tick)
    end,
    ---@param player_index integer
    ---@return FeederSelectionState?
    debug_get_feeder_overlay_state = function(player_index)
      storage_lib.ensure()
      return selection.feeder.state(player_index)
    end,
    ---@param player_index integer
    ---@return boolean
    debug_clear_feeder_overlay = function(player_index)
      storage_lib.ensure()
      return selection.feeder.clear(player_index)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return RegionReport?
    force_recompute_at_position = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      return regions_debug.force_recompute_at_position(surface, {x = x, y = y}, game.tick)
    end,
    ---@param surface_index integer
    ---@param region_x integer
    ---@param region_y integer
    ---@return RegionReport?
    get_region_by_coord = function(surface_index, region_x, region_y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      return regions.get_region_report_by_coord(surface, region_x, region_y, {fresh = true})
    end,
    ---@param force boolean?
    ---@return integer
    debug_enqueue_active_regions = function(force)
      storage_lib.ensure()
      return regions.refresh_active_regions(force ~= false)
    end,
    ---@param limit integer?
    ---@return {processed: integer, queued: integer}
    debug_process_region_refresh_queue = function(limit)
      storage_lib.ensure()
      return regions.process_queue(limit, game.tick)
    end,
    ---@param surface_index integer
    ---@param left number
    ---@param top number
    ---@param right number
    ---@param bottom number
    ---@param desired_count integer?
    ---@return integer
    seed_nut_trees_in_area = function(surface_index, left, top, right, bottom, desired_count)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return 0
      end

      return habitat.seed_nut_trees_in_area(surface, {
        left_top = {x = left, y = top},
        right_bottom = {x = right, y = bottom}
      }, desired_count, true)
    end,
    ---@param surface_index integer
    ---@param chunk_x integer
    ---@param chunk_y integer
    ---@return integer
    debug_seed_squirrel_chunk = function(surface_index, chunk_x, chunk_y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return 0
      end

      return squirrels.seed_chunk_population(surface, {x = chunk_x, y = chunk_y}, nil, game.tick)
    end,
    ---@param surface_index integer
    ---@return integer
    ensure_starting_grove = function(surface_index)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return 0
      end

      return habitat.ensure_starting_grove(surface)
    end,
    ---@param surface_index integer?
    ---@return integer
    force_mature_all_saplings = function(surface_index)
      storage_lib.ensure()
      return habitat.force_mature_all_saplings(game.tick, surface_index)
    end,
    ---@param surface_index integer?
    ---@return integer
    force_recover_all_harvested_nut_trees = function(surface_index)
      storage_lib.ensure()
      return habitat.force_recover_all_harvested_nut_trees(game.tick, surface_index)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return integer?
    debug_spawn_squirrel = function(surface_index, x, y)
      storage_lib.ensure()
      return squirrels.debug_spawn_squirrel(surface_index, {x = x, y = y}, game.tick)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return {best: RelocationCandidate?, candidates: RelocationCandidate[]}?
    debug_find_relocation_destination = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return nil
      end

      local best, candidates = relocation.find_destination(surface, {x = x, y = y}, game.tick)
      return {
        best = best,
        candidates = candidates
      }
    end,
    ---@param squirrel_id integer
    ---@param player_index integer?
    ---@return Incident?
    debug_relocate_squirrel = function(squirrel_id, player_index)
      storage_lib.ensure()
      local snapshot = squirrels.snapshot(squirrel_id)
      if not snapshot then
        return nil
      end

      local player = player_index and game.get_player(player_index)
      return incidents.report("relocation", game.surfaces[snapshot.surface_index], snapshot.position, player, game.tick, {
        squirrel_id = squirrel_id
      })
    end,
    ---@param squirrel_id integer
    ---@return boolean
    debug_kill_squirrel = function(squirrel_id)
      storage_lib.ensure()
      local entity = squirrels.entity_for_squirrel_id(squirrel_id)
      if not entity then
        return false
      end

      -- The kill has no player as the cause, so the runtime dispatch does not
      -- report it. Report it here as a kill without a player, before the
      -- entity dies, in the same order as the runtime dispatch: the region
      -- notes one death and no incident is recorded. The death then starts
      -- grief through the removal handler.
      incidents.report("death", entity.surface, entity.position, nil, game.tick)
      return entity.die(game.forces["player"])
    end,
    ---@param surface_index integer?
    ---@return integer
    debug_clear_surface_squirrels = function(surface_index)
      storage_lib.ensure()
      return squirrels.debug_clear_surface(surface_index)
    end,
    ---@param surface_index integer?
    ---@return SquirrelDebugReport
    debug_get_squirrel_report = function(surface_index)
      storage_lib.ensure()
      return squirrels.debug_report(surface_index, game.tick)
    end,
    ---@param squirrel_id integer
    ---@return SquirrelTargetReport?
    debug_get_squirrel_target = function(squirrel_id)
      storage_lib.ensure()
      return squirrels.debug_target_for_squirrel(squirrel_id, game.tick)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return integer
    debug_get_belt_block_count = function(surface_index, x, y)
      storage_lib.ensure()
      return squirrels.debug_belt_block_count(surface_index, {x = x, y = y})
    end,
    ---@param squirrel_id integer
    ---@return SquirrelSnapshot?
    debug_get_squirrel_snapshot = function(squirrel_id)
      storage_lib.ensure()
      return squirrels.snapshot(squirrel_id)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return integer
    debug_force_region_squirrels = function(surface_index, x, y)
      storage_lib.ensure()
      local surface = game.surfaces[surface_index]
      if not surface then
        return 0
      end

      local coord = regions.position_to_region_coord({x = x, y = y})
      return squirrels.ensure_population_in_region(surface, coord.x, coord.y, game.tick, true)
    end,
    ---@param surface_index integer
    ---@param x number
    ---@param y number
    ---@return SquirrelState
    debug_squirrel_state_at_position = function(surface_index, x, y)
      storage_lib.ensure()
      return squirrels.debug_state_for_position(surface_index, {x = x, y = y}, game.tick)
    end,
    ---@param item_name string
    ---@return number
    debug_squirrel_item_desirability = function(item_name)
      storage_lib.ensure()
      return squirrels.debug_item_desirability(item_name)
    end,
    ---@param surface_index integer
    ---@param squirrel_id integer
    ---@param x number
    ---@param y number
    ---@return SquirrelSnapshot?
    debug_force_belt_sit = function(surface_index, squirrel_id, x, y)
      storage_lib.ensure()
      return squirrels.debug_force_belt_sit(surface_index, squirrel_id, {x = x, y = y}, game.tick)
    end,
    ---@param surface_index integer
    ---@param squirrel_id integer
    ---@param x number
    ---@param y number
    ---@return SquirrelSnapshot?
    debug_force_single_belt_grab = function(surface_index, squirrel_id, x, y)
      storage_lib.ensure()
      return squirrels.debug_force_single_belt_grab(surface_index, squirrel_id, {x = x, y = y}, game.tick)
    end,
    ---@param duration integer
    ---@return SquirrelDebugReport
    debug_advance_squirrel_runtime = function(duration)
      storage_lib.ensure()
      return squirrels.debug_advance_runtime(duration, game.tick)
    end,
    ---@param surface_index integer?
    ---@return integer
    debug_cleanup_empty_stashes = function(surface_index)
      storage_lib.ensure()
      return squirrels.cleanup_empty_stashes(surface_index)
    end,
    ---@param player_index integer
    ---@param x number
    ---@param y number
    ---@param tick integer?
    ---@return integer? the incident id
    debug_handle_player_step = function(player_index, x, y, tick)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      if not (player and player.valid and player.surface) then
        return nil
      end

      local squirrel = deps.find_squirrel_at_position(player.surface, {x = x, y = y})
      if not squirrel then
        return nil
      end

      -- Stepping still reports rough handling until the planned F2 change removes
      -- this path. GLOSSARY.md already describes the state after F2.
      local incident = incidents.report("rough-handling", squirrel.surface, squirrel.position, player, tick or game.tick, {entity = squirrel})
      return incident and incident.incident_id or nil
    end,
    ---@param surface_index integer?
    ---@return Incident[]
    debug_get_squirrel_incidents = function(surface_index)
      storage_lib.ensure()
      local all_incidents = {}

      for _, incident in pairs(storage.squirrel_incidents or {}) do
        if not surface_index or incident.surface_index == surface_index then
          all_incidents[#all_incidents + 1] = incident
        end
      end

      table.sort(all_incidents, function(left, right)
        return left.incident_id < right.incident_id
      end)

      return all_incidents
    end,
    ---@param surface_index integer
    ---@param player_index integer
    ---@return RetaliationState
    debug_get_retaliation_state = function(surface_index, player_index)
      storage_lib.ensure()
      return retaliation.state(surface_index, player_index)
    end,
    ---@param player_index integer?
    ---@return {kind: string, player_index: integer, incident_id: integer, expires_tick: integer, entity_unit_number: integer?}[]
    debug_get_retaliation_feedback = function(player_index)
      storage_lib.ensure()
      local entries = {}

      for _, entry in ipairs(retaliation.storage_feedback()) do
        if not player_index or entry.player_index == player_index then
          entries[#entries + 1] = {
            kind = entry.kind,
            player_index = entry.player_index,
            incident_id = entry.incident_id,
            expires_tick = entry.expires_tick,
            entity_unit_number = entry.entity_unit_number
          }
        end
      end

      return entries
    end,
    ---@param player_index integer
    ---@param tick integer?
    ---@return {name: string, unit_number: integer?, surface_index: integer, via_lock: boolean?}?
    debug_refresh_player_selection = function(player_index, tick)
      storage_lib.ensure()
      local player = game.get_player(player_index)
      if not (player and player.valid) then
        return nil
      end

      local restored = selection.squirrel.refresh(player, tick or game.tick)
      selection.update_for_player(player, tick or game.tick)

      local selected = player.selected or restored
      if selected and selected.valid then
        return {
          name = selected.name,
          unit_number = selected.unit_number,
          surface_index = selected.surface.index
        }
      end

      local lock = selection.squirrel.lock_state(player_index)
      if not lock then
        return nil
      end

      return {
        name = squirrels.entity_for_squirrel_id(lock.squirrel_id) and squirrels.entity_for_squirrel_id(lock.squirrel_id).name or constants.names.squirrel,
        unit_number = lock.squirrel_unit_number,
        surface_index = lock.surface_index,
        via_lock = true
      }
    end,
    ---@param player_index integer
    ---@return SquirrelSelectionLock?
    debug_get_squirrel_selection_lock = function(player_index)
      storage_lib.ensure()
      return selection.squirrel.lock_state(player_index)
    end,
    ---@param tick integer?
    ---@return boolean
    debug_refresh_locked_squirrel_selections = function(tick)
      storage_lib.ensure()
      selection.refresh_locked_squirrel_selections(tick or game.tick)
      return true
    end,
    ---@param tick integer?
    ---@return integer
    debug_process_retaliation_feedback_expiry = function(tick)
      storage_lib.ensure()
      return retaliation.process_feedback_expiry(tick or game.tick)
    end,
    ---@param tick integer?
    ---@return {launched: integer}
    debug_process_retaliation_waves = function(tick)
      storage_lib.ensure()
      return retaliation.process_waves(tick or game.tick)
    end
  })
end

return module
