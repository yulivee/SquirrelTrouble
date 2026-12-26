local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local decisions = require("scripts.squirrels.decisions")
local flee = require("scripts.squirrels.flee")
local position_ops = require("scripts.squirrels.position")
local storage_ops = require("scripts.squirrels.storage")
local intent_ops = require("scripts.squirrels.intent")
local item_choice = require("scripts.squirrels.item_choice")
local targeting = require("scripts.squirrels.targeting")
local carrying_ops = require("scripts.squirrels.carrying")
local stash_ops = require("scripts.squirrels.stash")
local belt_ops = require("scripts.squirrels.belt")
local debug_module = require("scripts.squirrels.debug")
local view_module = require("scripts.squirrels.view")
local population_module = require("scripts.squirrels.population")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")
local modes = require("scripts.squirrels.modes")
local belt_theft = require("scripts.squirrels.belt_theft")
local movement_ops = require("scripts.squirrels.movement")
local record_ops = require("scripts.squirrels.record")
local variant_ops = require("scripts.squirrels.variant")

local squirrels = {}
local HURT_SOUND = "squirrel-madness-angry-squeak"

local function is_squirrel_entity_name(name)
  return constants.squirrel_entity_names[name] == true
end

local function is_squirrel_entity(entity)
  return entity and entity.valid and is_squirrel_entity_name(entity.name)
end

local clone_position = position_ops.clone
local reached_position = position_ops.reached_position

local active_region_key = storage_ops.active_region_key

local function ensure_squirrel_force()
  local force = game.forces[constants.squirrel_force_name]
  if not force then
    force = game.create_force(constants.squirrel_force_name)
  end

  for _, other_force in pairs(game.forces) do
    if other_force.valid and other_force.name ~= force.name then
      local allied = other_force.name == "enemy" or other_force.name == "neutral"
      force.set_friend(other_force, allied)
      other_force.set_friend(force, allied)
      force.set_cease_fire(other_force, allied)
      other_force.set_cease_fire(force, allied)
    end
  end

  return force
end

local get_squirrel_store = storage_ops.get_squirrel_store
local get_entity_squirrel_index = storage_ops.get_entity_squirrel_index

local get_region_activity = state_ops.get_region_activity

local resolve_entity_reference = target_ops.resolve_entity_reference

local state_wander_distance = intent_ops.state_wander_distance
local find_local_target = targeting.find_local_target
local find_excursion_target = targeting.find_excursion_target

local clear_belt_ride = belt_ops.clear_belt_ride
local advance_belt_ride = belt_ops.advance_belt_ride
local advance_active_belt_riders = belt_ops.advance_active_belt_riders

local set_record_stash = stash_ops.set_record_stash
local inventory_total_count = stash_ops.inventory_total_count

squirrels.cleanup_empty_stashes = stash_ops.cleanup_empty_stashes

local create_record = record_ops.create_record
local remove_record = record_ops.remove_record
local index_record = record_ops.index_record
local unindex_record = record_ops.unindex_record

squirrels.normalize_entity_variants = variant_ops.normalize_entity_variants

local stop_entity = movement_ops.stop_entity

local enter_idle = modes.enter_idle
local send_home = modes.send_home
local start_retreat = modes.start_retreat

local approach_excursion_target = decisions.approach_excursion_target
local process_arrival = decisions.process_arrival
local process_idle_decision = decisions.process_idle_decision
local start_belt_block = belt_theft.start_belt_block
local perform_belt_theft = belt_theft.perform_belt_theft

local function chunk_area(chunk_position)
  local left = chunk_position.x * constants.chunk_size
  local top = chunk_position.y * constants.chunk_size

  return {
    left_top = {x = left, y = top},
    right_bottom = {
      x = left + constants.chunk_size,
      y = top + constants.chunk_size
    }
  }
end

local current_fear_position = flee.current_fear_position
local set_squirrel_fear = flee.set_squirrel_fear
local flee_is_stuck = flee.flee_is_stuck
local start_flee = flee.start_flee

local spill = carrying_ops.spill

local population_ops = population_module.install({
  create_record = create_record,
  process_idle_decision = process_idle_decision,
  ensure_squirrel_force = ensure_squirrel_force,
  chunk_area = chunk_area,
  remove_record = remove_record,
  deposit_or_spill = carrying_ops.deposit_or_spill
})

local spawn_position_near_anchor = population_ops.spawn_position_near_anchor
local eligible_spawn_position = population_ops.eligible_spawn_position
local count_region_squirrels = population_ops.count_region_squirrels
local active_region_coords = population_ops.active_region_coords
local cull_inactive_squirrels = population_ops.cull_inactive_squirrels

squirrels.ensure_population_in_region = population_ops.ensure_population_in_region
squirrels.seed_chunk_population = population_ops.seed_chunk_population

local function cleanup_invalid_squirrels(tick)
  storage.squirrel_last_cleanup_tick = storage.squirrel_last_cleanup_tick or 0
  if tick < (storage.squirrel_last_cleanup_tick + constants.squirrel_cleanup_interval) then
    return
  end

  storage.squirrel_last_cleanup_tick = tick

  for squirrel_id, record in pairs(get_squirrel_store()) do
    local entity = resolve_entity_reference(record.entity)
    if not (entity and entity.valid) then
      -- The entity vanished without a removal event. LuaEntity.destroy() does not raise one unless the
      -- caller passes raise_destroy, so a console command, another mod, or a deleted chunk can strand a
      -- record here with cargo still on it. Stolen goods must be recoverable, never silently deleted.
      local surface = game.surfaces[record.surface_index]
      if surface and surface.valid then
        spill(record, surface, record.home_position)
      end

      remove_record(squirrel_id)
    end
  end
end

function squirrels.on_tick(tick)
  advance_active_belt_riders(tick)
  cleanup_invalid_squirrels(tick)

  for _, record in pairs(get_squirrel_store()) do
    local entity = resolve_entity_reference(record.entity)
    if entity and entity.valid and record.mode == "flee" then
      local fear_position = current_fear_position(record, tick)

      if not fear_position then
        process_idle_decision(record, entity, tick)
      elseif
        flee_is_stuck(record, entity, tick)
        or
        (record.destination and reached_position(entity, record.destination, record.arrival_distance))
        or tick >= record.action_due_tick
      then
        start_flee(record, entity, tick, fear_position)
      end
    end
  end

  if tick % constants.squirrel_update_interval == 0 then
    local active_coords = active_region_coords()
    local active_lookup = {}

    for _, coord in ipairs(active_coords) do
      active_lookup[active_region_key(coord.surface_index, coord.region_x, coord.region_y)] = true
    end

    cull_inactive_squirrels(active_lookup)

    for _, coord in ipairs(active_coords) do
      local surface = game.surfaces[coord.surface_index]
      if surface then
        squirrels.ensure_population_in_region(surface, coord.region_x, coord.region_y, tick)
      end
    end

    squirrels.cleanup_empty_stashes()

    for _, record in pairs(get_squirrel_store()) do
      local entity = resolve_entity_reference(record.entity)
      if entity and entity.valid then
        if record.mode == "idle" and tick >= record.next_decision_tick then
          process_idle_decision(record, entity, tick)
        elseif record.mode == "roam" and approach_excursion_target(record, entity, tick) then -- luacheck: ignore 542
          -- Roaming excursions commit to real targets once the squirrel reaches them.
        elseif
          record.mode == "roam"
          and record.destination
          and reached_position(entity, record.destination, record.arrival_distance)
        then
          process_arrival(record, entity, tick)
        elseif record.mode == "roam" and tick >= record.action_due_tick then
          enter_idle(record, entity, tick)
        elseif tick >= record.action_due_tick then
          process_arrival(record, entity, tick)
        elseif
          record.mode ~= "roam"
          and record.destination
          and reached_position(entity, record.destination, record.arrival_distance)
        then
          process_arrival(record, entity, tick)
        end
      end
    end
  end
end

function squirrels.on_squirrel_removed(entity, tick)
  if not is_squirrel_entity(entity) then
    return
  end

  local squirrel_id = entity.unit_number and get_entity_squirrel_index()[entity.unit_number] or nil
  local record = squirrel_id and get_squirrel_store()[squirrel_id] or nil

  if record then
    spill(record, entity.surface, entity.position)
  end

  local coord = regions.position_to_region_coord(entity.position)
  get_region_activity(entity.surface.index, coord.x, coord.y).grief_until_tick =
    (tick or game.tick) + constants.squirrel_grief_duration
  if squirrel_id then
    remove_record(squirrel_id)
  end
end

local function flee_from_player(entity, tick, player)
  local squirrel_id = entity.unit_number and get_entity_squirrel_index()[entity.unit_number] or nil
  local record = squirrel_id and get_squirrel_store()[squirrel_id] or nil
  if not record then
    return nil
  end

  local current_tick = tick or game.tick
  local fear_until_tick = set_squirrel_fear(record, player, current_tick)
  local fear_position = current_fear_position(record, current_tick)

  if fear_until_tick and fear_position then
    start_flee(record, entity, current_tick, fear_position)
  elseif record.carrying then
    start_retreat(record, entity, current_tick)
  else
    send_home(record, entity, current_tick)
  end

  return resolve_entity_reference(record.entity)
end

-- The squirrel's reaction to rough handling by player: it flees (or retreats
-- or goes home) and squeaks. Returns the squirrel's current entity, which can
-- differ from entity after a variant swap.
function squirrels.on_hurt(entity, tick, player)
  local active_entity = flee_from_player(entity, tick, player) or entity
  player.play_sound({
    path = HURT_SOUND,
    volume_modifier = 0.85
  })
  active_entity.surface.play_sound({
    path = HURT_SOUND,
    position = active_entity.position,
    volume_modifier = 0.65
  })
  return active_entity
end

function squirrels.relocate_squirrel(squirrel_id, region_x, region_y, tick)
  local record = get_squirrel_store()[squirrel_id]
  local entity = record and resolve_entity_reference(record.entity) or nil
  if not (record and entity and entity.valid) then
    return nil
  end

  local surface = entity.surface
  local squirrel_force = ensure_squirrel_force()
  local destination = eligible_spawn_position(surface, region_x, region_y, count_region_squirrels(surface.index, region_x, region_y), squirrel_force)
  if not destination then
    return nil
  end

  spill(record, surface, entity.position)

  clear_belt_ride(record)
  unindex_record(record)

  if not entity.teleport(destination) then
    index_record(record)
    return nil
  end

  record.surface_index = surface.index
  record.region_x = region_x
  record.region_y = region_y
  record.home_position = clone_position(destination)
  record.state = "calm"
  record.mode = "idle"
  record.intent = nil
  record.target = nil
  record.destination = nil
  record.excursion_target = nil
  record.excursion_intent = nil
  record.arrival_distance = nil
  record.blocking_until_tick = nil
  record.belt_ride = nil
  record.action_due_tick = tick or game.tick
  record.next_decision_tick = (tick or game.tick) + constants.squirrel_decision_interval
  record.last_action_tick = tick or game.tick
  set_record_stash(record, nil)
  index_record(record)
  stop_entity(entity)

  return {
    position = clone_position(destination),
    region_x = region_x,
    region_y = region_y
  }
end

function squirrels.squirrel_id_for_entity(entity)
  if not (is_squirrel_entity(entity) and entity.unit_number) then
    return nil
  end

  return get_entity_squirrel_index()[entity.unit_number]
end

function squirrels.is_squirrel_entity(entity)
  return is_squirrel_entity(entity)
end

function squirrels.entity_for_squirrel_id(squirrel_id)
  local record = squirrel_id and get_squirrel_store()[squirrel_id] or nil
  local entity = record and resolve_entity_reference(record.entity) or nil
  if not (entity and entity.valid) then
    return nil
  end

  return entity
end

local view_ops = view_module.install({
  is_squirrel_entity = is_squirrel_entity,
  state_local_target_radius = intent_ops.state_local_target_radius,
  state_wander_distance = state_wander_distance
})

squirrels.snapshot = view_ops.snapshot
squirrels.selection_overlay_state = view_ops.selection_overlay_state

local debug_ops = debug_module.install({
  create_record = create_record,
  ensure_squirrel_force = ensure_squirrel_force,
  spawn_position_near_anchor = spawn_position_near_anchor,
  remove_record = remove_record,
  choose_belt_item = item_choice.choose_belt_item,
  start_belt_block = start_belt_block,
  advance_belt_ride = advance_belt_ride,
  perform_belt_theft = perform_belt_theft,
  find_local_target = find_local_target,
  find_excursion_target = find_excursion_target,
  inventory_total_count = inventory_total_count,
  item_desirability = item_choice.item_desirability,
  on_tick = squirrels.on_tick,
  snapshot = view_ops.snapshot
})

squirrels.debug_spawn_squirrel = debug_ops.debug_spawn_squirrel
squirrels.debug_clear_surface = debug_ops.debug_clear_surface
squirrels.debug_force_belt_sit = debug_ops.debug_force_belt_sit
squirrels.debug_force_single_belt_grab = debug_ops.debug_force_single_belt_grab
squirrels.debug_advance_runtime = debug_ops.debug_advance_runtime
squirrels.debug_target_for_squirrel = debug_ops.debug_target_for_squirrel
squirrels.debug_report = debug_ops.debug_report
squirrels.debug_state_for_position = debug_ops.debug_state_for_position
squirrels.debug_item_desirability = debug_ops.debug_item_desirability
squirrels.debug_belt_block_count = debug_ops.debug_belt_block_count

return squirrels
