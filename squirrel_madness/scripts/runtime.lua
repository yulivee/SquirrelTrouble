local constants = require("scripts.constants")
local debug = require("scripts.debug.module")
local feeders = require("scripts.feeders.module")
local habitat = require("scripts.habitat.module")
local incidents = require("scripts.incidents.module")
local living_trees = require("scripts.living_trees")
local regions = require("scripts.regions.module")
local retaliation = require("scripts.retaliation.module")
local selection = require("scripts.selection.module")
local squirrel_steps = require("scripts.squirrel_steps")
local squirrels = require("scripts.squirrels.module")
local storage_lib = require("scripts.storage")
local surface_data = require("scripts.surface_data")

local runtime = {}

---@alias EntityCreatedEvent EventData.on_built_entity|EventData.on_robot_built_entity|EventData.script_raised_built|EventData.script_raised_revive
---@alias EntityRemovedEvent EventData.on_player_mined_entity|EventData.on_robot_mined_entity|EventData.on_entity_died|EventData.script_raised_destroy

---@param event EventData.on_selected_entity_changed
local function on_selected_entity_changed(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  selection.update_for_player(player, event.tick)
end

---@param player LuaPlayer
local function survey_region_for_player(player)
  selection.survey.run_for_player(player)
end

---@param actor LuaEntity?
---@return integer?
local function player_index_from_actor(actor)
  if not (actor and actor.valid) then
    return nil
  end

  if actor.type == "character" and actor.player then
    return actor.player.index
  end

  return nil
end


local function on_init()
  storage_lib.ensure()
  selection.reset()
  feeders.rebuild_tracking()
  local nauvis = game.surfaces[constants.primary_surface_name]
  if nauvis then
    habitat.ensure_starting_grove(nauvis)
  end
  feeders.sync_registered()
  regions.refresh_active_regions(true)
  regions.process_queue(constants.region_refresh_batch_size, game.tick)
end

local function on_configuration_changed()
  storage_lib.ensure()
  selection.reset()
  feeders.rebuild_tracking()
  squirrels.normalize_entity_variants()
  feeders.sync_registered()
  regions.refresh_active_regions(true)
end

local function on_periodic_refresh()
  storage_lib.ensure()
  habitat.resolve_pending_replacements(game.tick)
  habitat.recover_ready_harvested_nut_trees(game.tick)
  habitat.mature_ready_saplings(game.tick)
  squirrels.forget_expired_targets(game.tick)
  incidents.forget_expired_rough_handling(game.tick)
  incidents.forget_expired_incidents(game.tick)
  regions.forget_expired_events(game.tick)
  squirrels.forget_unused_belt_blocks()
  regions.refresh_active_regions(true)
end

---@param event EventData.on_tick
local function on_tick(event)
  if storage and storage.pending_entity_replacements and #storage.pending_entity_replacements > 0 then
    habitat.resolve_pending_replacements(event.tick)
  end

  regions.refresh_active_regions(false)
  regions.process_queue(constants.region_refresh_batch_size, event.tick)
  selection.refresh_locked_squirrel_selections(event.tick)

  if event.tick % constants.feeder_visual_update_interval == 0 then
    feeders.sync_registered()
  end

  selection.refresh_overlays(event.tick)

  retaliation.process_feedback_expiry(event.tick)
  retaliation.process_waves(event.tick)

  squirrels.on_tick(event.tick)
end

---@param event EntityRemovedEvent
local function on_entity_removed(event)
  local entity = event.entity
  if not (entity and entity.valid) then
    return
  end

  if entity.name == constants.names.nut_sapling then
    habitat.unregister_sapling(entity.surface.index, entity.position)
    return
  end

  if squirrels.is_squirrel_entity(entity) then
    selection.squirrel.clear_entity(entity)

    if event.name == defines.events.on_entity_died then
      local player_index = player_index_from_actor(event.cause)
      if player_index then
        incidents.report_death(entity.surface, entity.position, game.get_player(player_index), game.tick)
      end
    end

    squirrels.on_squirrel_removed(entity, game.tick)
    return
  end

  if entity.name == constants.names.nut_tree then
    if event.name == defines.events.on_player_mined_entity or event.name == defines.events.on_robot_mined_entity then
      habitat.harvest_nut_tree(entity, game.tick)

      if event.player_index then
        habitat.maybe_show_harvest_hint(event.player_index)
      end

      return
    end
  elseif entity.name == constants.names.nut_tree_harvested then
    habitat.unregister_harvested_nut_tree(entity.surface.index, entity.position)
  end

  if living_trees.is_living(entity) then
    regions.note_tree_loss(entity.surface.index, entity.position, 1, game.tick)
    habitat.maybe_show_deforestation_hint(event.player_index, entity.surface, entity.position, game.tick)
    return
  end

  if feeders.is_feeder_entity(entity) then
    feeders.unregister(entity)
    return
  end

  if entity.name == constants.names.survey_station then
    selection.survey.clear_entity(entity)
    regions.mark_dirty(entity.surface.index, entity.position)
  end
end

---@param event EntityCreatedEvent
local function on_entity_created(event)
  local entity = event.entity
  if not (entity and entity.valid) then
    return
  end

  if entity.name == constants.names.nut_sapling then
    habitat.register_sapling(entity, game.tick)

    if event.player_index then
      habitat.maybe_show_sapling_hint(event.player_index)
    end
  elseif feeders.is_feeder_entity(entity) then
    feeders.register(entity)

    if event.player_index then
      local player = game.get_player(event.player_index)
      if player then
        player.print({"message.squirrel-madness-feeder-placed"})
      end
    end
  elseif entity.name == constants.names.survey_station then
    regions.mark_dirty(entity.surface.index, entity.position)

    if event.player_index then
      local player = game.get_player(event.player_index)
      if player then
        player.print({"message.squirrel-madness-survey-station-placed"})
      end
    end
  end
end

-- An entity that another mod cloned. No player built it, so no message appears.
---@param event EventData.on_entity_cloned
local function on_entity_cloned(event)
  local clone = event.destination
  if not (clone and clone.valid) then
    return
  end

  if habitat.is_tracked_tree(clone) then
    habitat.register_cloned_tree(event.source, clone, event.tick)
  elseif feeders.is_feeder_entity(clone) then
    feeders.register(clone)
  elseif clone.name == constants.names.stash then
    squirrels.register_cloned_stash(clone)
  elseif squirrels.is_squirrel_entity(clone) then
    -- The population refills itself. Without raise_destroy, no incident, no grief and no loot follows.
    clone.destroy()
  end
end

-- A sapling, harvested nut tree or feeder that another mod moved. The event filter leaves out squirrels and stashes:
-- their records hold the entity, so they stay valid.
---@param event EventData.script_raised_teleported
local function on_entity_teleported(event)
  local entity = event.entity
  if not (entity and entity.valid) then
    return
  end

  if habitat.is_tracked_tree(entity) then
    habitat.move_tracked_tree(entity, event.old_surface_index, event.old_position, event.tick)
  else
    feeders.register(entity)
  end

  regions.mark_dirty(event.old_surface_index, event.old_position)
end

---@param event EventData.on_chunk_generated
local function on_chunk_generated(event)
  storage_lib.ensure()
  habitat.seed_chunk(event.surface, event.position, event.area)
  squirrels.seed_chunk_population(event.surface, event.position, event.area, game.tick)
end

---@param event EventData.on_surface_deleted|EventData.on_surface_cleared
local function on_surface_emptied(event)
  storage_lib.ensure()
  surface_data.remove(event.surface_index)
end

---@param event EventData.on_research_finished
local function on_research_finished(event)
  storage_lib.ensure()
  habitat.on_research_finished(event.research)
end

---@param event EventData.on_entity_damaged
local function on_squirrel_damaged(event)
  local entity = event.entity
  if not squirrels.is_squirrel_entity(entity) then
    return
  end

  local player_index = player_index_from_actor(event.cause) or player_index_from_actor(event.source)
  if not player_index then
    return
  end

  local player = game.get_player(player_index)
  if not player then
    return
  end

  if event.final_health <= 0 then
    return
  end

  incidents.report_rough_handling(entity, player, event.tick)
end

---@param event EventData.on_player_changed_position
local function on_player_changed_position(event)
  local player = game.get_player(event.player_index)
  if not (player and player.valid) then
    return
  end

  -- In remote view, position and surface are those of the map view.
  squirrel_steps.step(player, player.physical_surface, player.physical_position, event.tick)
end

---@param event EventData.CustomInputEvent
local function on_custom_input(event)
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  if event.input_name == constants.names.survey_input then
    survey_region_for_player(player)
  elseif event.input_name == constants.names.relocation_input then
    incidents.relocate_selected_squirrel(player, event.tick)
  end
end


---@param events defines.events[]
---@param handler fun(event: EntityCreatedEvent)|fun(event: EntityRemovedEvent)
local function register_events(events, handler)
  for _, event_id in ipairs(events) do
    script.on_event(event_id, handler)
  end
end

function runtime.register()
  debug.install()

  script.on_init(on_init)
  script.on_event(defines.events.on_tick, on_tick)
  script.on_configuration_changed(on_configuration_changed)
  script.on_nth_tick(constants.region_update_interval, on_periodic_refresh)
  register_events({
    defines.events.on_player_mined_entity,
    defines.events.on_robot_mined_entity,
    defines.events.on_entity_died,
    defines.events.script_raised_destroy
  }, on_entity_removed)
  script.on_event(defines.events.on_entity_damaged, on_squirrel_damaged, {
    {filter = "name", name = constants.names.squirrel},
    {filter = "name", name = constants.names.squirrel_sitting},
    {filter = "name", name = constants.names.squirrel_belt_crouching},
    {filter = "name", name = constants.names.squirrel_belt_reaching},
    {filter = "name", name = constants.names.squirrel_belt_holding}
  })
  register_events({
    defines.events.on_built_entity,
    defines.events.on_robot_built_entity,
    defines.events.script_raised_built,
    defines.events.script_raised_revive
  }, on_entity_created)
  script.on_event(defines.events.on_entity_cloned, on_entity_cloned, {
    {filter = "name", name = constants.names.nut_sapling},
    {filter = "name", name = constants.names.nut_tree_harvested},
    {filter = "name", name = constants.names.feeder},
    {filter = "name", name = constants.names.steel_feeder},
    {filter = "name", name = constants.names.stash},
    {filter = "name", name = constants.names.squirrel},
    {filter = "name", name = constants.names.squirrel_panicked},
    {filter = "name", name = constants.names.squirrel_sitting},
    {filter = "name", name = constants.names.squirrel_belt_crouching},
    {filter = "name", name = constants.names.squirrel_belt_reaching},
    {filter = "name", name = constants.names.squirrel_belt_holding}
  })
  script.on_event(defines.events.script_raised_teleported, on_entity_teleported, {
    {filter = "name", name = constants.names.nut_sapling},
    {filter = "name", name = constants.names.nut_tree_harvested},
    {filter = "name", name = constants.names.feeder},
    {filter = "name", name = constants.names.steel_feeder}
  })
  script.on_event(defines.events.on_chunk_generated, on_chunk_generated)
  script.on_event({defines.events.on_surface_deleted, defines.events.on_surface_cleared}, on_surface_emptied)
  script.on_event(defines.events.on_player_changed_position, on_player_changed_position)
  script.on_event(defines.events.on_selected_entity_changed, on_selected_entity_changed)
  script.on_event(defines.events.on_research_finished, on_research_finished)
  script.on_event(constants.names.survey_input, on_custom_input)
  script.on_event(constants.names.relocation_input, on_custom_input)
end

return runtime
