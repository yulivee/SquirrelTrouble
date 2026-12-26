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
local cooldowns = require("scripts.squirrels.cooldowns")
local movement_ops = require("scripts.squirrels.movement")
local record_ops = require("scripts.squirrels.record")
local variant_ops = require("scripts.squirrels.variant")

local squirrels = {}
local HURT_SOUND = "squirrel-madness-angry-squeak"

---@param name string
---@return boolean
local function is_squirrel_entity_name(name)
  return constants.squirrel_entity_names[name] == true
end

---@param entity LuaEntity?
---@return boolean?
---@return_cast entity LuaEntity
local function is_squirrel_entity(entity)
  return entity and entity.valid and is_squirrel_entity_name(entity.name)
end

---@return LuaForce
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

squirrels.cleanup_empty_stashes = stash_ops.cleanup_empty_stashes

squirrels.forget_expired_targets = cooldowns.forget_expired_targets

squirrels.forget_unused_belt_blocks = belt_ops.forget_unused_belt_blocks

squirrels.normalize_entity_variants = variant_ops.normalize_entity_variants

function squirrels.rebuild_indexes()
  record_ops.index_all_records()
  stash_ops.index_all_stashes()
  stash_ops.recount_stash_targets()
end

---@param chunk_position ChunkPosition
---@return Area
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

local population_ops = population_module.install({
  create_record = record_ops.create_record,
  process_idle_decision = decisions.process_idle_decision,
  ensure_squirrel_force = ensure_squirrel_force,
  chunk_area = chunk_area,
  remove_record = record_ops.remove_record,
  deposit_or_spill = carrying_ops.deposit_or_spill
})

squirrels.ensure_population_in_region = population_ops.ensure_population_in_region
squirrels.seed_chunk_population = population_ops.seed_chunk_population

---@param tick integer
local function remove_vanished_squirrels(tick)
  storage.squirrel_last_cleanup_tick = storage.squirrel_last_cleanup_tick or 0
  if tick < (storage.squirrel_last_cleanup_tick + constants.squirrel_cleanup_interval) then
    return
  end

  storage.squirrel_last_cleanup_tick = tick

  for squirrel_id, record in pairs(storage_ops.get_squirrel_store()) do
    local entity = target_ops.resolve_entity_reference(record.entity)
    if not (entity and entity.valid) then
      -- The entity vanished without a removal event. LuaEntity.destroy() does not raise one unless the
      -- caller passes raise_destroy, so a console command, another mod, or a deleted chunk can strand a
      -- record here with cargo still on it. Stolen goods must be recoverable. They are lost only
      -- when the ground at the home was deleted and no other ground is near.
      local surface = game.surfaces[record.surface_index]
      if surface and surface.valid then
        carrying_ops.spill(record, surface, record.home_position)
      end

      record_ops.remove_record(squirrel_id)
    end
  end
end

-- For surfaces that are gone: the loot goes with them.
---@param is_gone fun(surface_index: integer): boolean
function squirrels.remove_records_by_surface(is_gone)
  for squirrel_id, record in pairs(storage_ops.get_squirrel_store()) do
    if is_gone(record.surface_index) then
      record_ops.remove_record(squirrel_id)
    end
  end
end

---@param update fun(record: SquirrelRecord, entity: LuaEntity, tick: integer)
---@param tick integer
local function update_each_squirrel(update, tick)
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local entity = target_ops.resolve_entity_reference(record.entity)
    if entity then
      update(record, entity, tick)
    end
  end
end

---@param tick integer
local function update_regions(tick)
  local active_coords = population_ops.active_region_coords()
  local active_lookup = {}

  for _, coord in ipairs(active_coords) do
    active_lookup[storage_ops.active_region_key(coord.surface_index, coord.region_x, coord.region_y)] = true
  end

  population_ops.remove_distant_squirrels(active_lookup)

  for _, coord in ipairs(active_coords) do
    local surface = game.surfaces[coord.surface_index]
    if surface then
      squirrels.ensure_population_in_region(surface, coord.region_x, coord.region_y, tick)
    end
  end

  squirrels.cleanup_empty_stashes()
end

-- A fleeing squirrel moves on in every tick, and before the regions change. The other squirrels wait
-- for the update interval, and a squirrel whose fear has just ended can be updated again in the same tick.
---@param tick integer
function squirrels.on_tick(tick)
  belt_ops.advance_active_belt_riders(tick)
  remove_vanished_squirrels(tick)
  update_each_squirrel(decisions.update_fleeing_squirrel, tick)

  if tick % constants.squirrel_update_interval == 0 then
    update_regions(tick)
    update_each_squirrel(decisions.update_squirrel, tick)
  end
end

---@param entity LuaEntity?
---@param tick integer?
function squirrels.on_squirrel_removed(entity, tick)
  if not is_squirrel_entity(entity) then
    return
  end

  local squirrel_id = entity.unit_number and storage_ops.get_entity_squirrel_index()[entity.unit_number] or nil
  local record = squirrel_id and storage_ops.get_squirrel_store()[squirrel_id] or nil

  if record then
    carrying_ops.spill(record, entity.surface, entity.position)
  end

  local coord = regions.position_to_region_coord(entity.position)
  state_ops.get_region_activity(entity.surface.index, coord.x, coord.y).grief_until_tick =
    (tick or game.tick) + constants.squirrel_grief_duration
  if squirrel_id then
    record_ops.remove_record(squirrel_id)
  end
end

---@param entity LuaEntity
---@param tick integer?
---@param player LuaPlayer
---@return LuaEntity?
local function flee_from_player(entity, tick, player)
  local squirrel_id = entity.unit_number and storage_ops.get_entity_squirrel_index()[entity.unit_number] or nil
  local record = squirrel_id and storage_ops.get_squirrel_store()[squirrel_id] or nil
  if not record then
    return nil
  end

  local current_tick = tick or game.tick
  local fear_until_tick = flee.set_squirrel_fear(record, player, current_tick)
  local fear_position = flee.current_fear_position(record, current_tick)

  if fear_until_tick and fear_position then
    flee.start_flee(record, entity, current_tick, fear_position)
  elseif record.carrying then
    modes.start_retreat(record, entity, current_tick)
  else
    modes.send_home(record, entity, current_tick)
  end

  return target_ops.resolve_entity_reference(record.entity)
end

-- The squirrel's reaction to rough handling by player: it flees (or retreats
-- or goes home) and squeaks. Returns the squirrel's current entity, which can
-- differ from entity after a variant swap.
---@param entity LuaEntity
---@param tick integer?
---@param player LuaPlayer
---@return LuaEntity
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

---@param squirrel_id integer
---@param region_x integer
---@param region_y integer
---@param tick integer?
---@return {position: MapPosition.struct, region_x: integer, region_y: integer}?
function squirrels.relocate_squirrel(squirrel_id, region_x, region_y, tick)
  local record = storage_ops.get_squirrel_store()[squirrel_id]
  local entity = record and target_ops.resolve_entity_reference(record.entity) or nil
  if not (record and entity and entity.valid) then
    return nil
  end

  local surface = entity.surface
  local squirrel_force = ensure_squirrel_force()
  local destination = population_ops.eligible_spawn_position(surface, region_x, region_y, population_ops.count_region_squirrels(surface.index, region_x, region_y), squirrel_force)
  if not destination then
    return nil
  end

  carrying_ops.spill(record, surface, entity.position)

  belt_ops.clear_belt_ride(record)
  record_ops.unindex_record(record)

  if not entity.teleport(destination) then
    record_ops.index_record(record)
    return nil
  end

  record.surface_index = surface.index
  record.region_x = region_x
  record.region_y = region_y
  record.home_position = position_ops.clone(destination)
  record.relocated = true
  flee.clear_squirrel_fear(record)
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
  stash_ops.set_record_stash(record, nil)
  record_ops.index_record(record)
  movement_ops.stop_entity(entity)

  return {
    position = position_ops.clone(destination),
    region_x = region_x,
    region_y = region_y
  }
end

---@param entity LuaEntity?
---@return integer?
function squirrels.squirrel_id_for_entity(entity)
  if not (is_squirrel_entity(entity) and entity.unit_number) then
    return nil
  end

  return storage_ops.get_entity_squirrel_index()[entity.unit_number]
end

---@param entity LuaEntity?
---@return boolean?
---@return_cast entity LuaEntity
function squirrels.is_squirrel_entity(entity)
  return is_squirrel_entity(entity)
end

---@param squirrel_id integer?
---@return LuaEntity?
function squirrels.entity_for_squirrel_id(squirrel_id)
  local record = squirrel_id and storage_ops.get_squirrel_store()[squirrel_id] or nil
  local entity = record and target_ops.resolve_entity_reference(record.entity) or nil
  if not (entity and entity.valid) then
    return nil
  end

  return entity
end

local view_ops = view_module.install({
  is_squirrel_entity = is_squirrel_entity,
  state_local_target_radius = intent_ops.state_local_target_radius,
  state_wander_distance = intent_ops.state_wander_distance
})

squirrels.snapshot = view_ops.snapshot
squirrels.selection_overlay_state = view_ops.selection_overlay_state

local debug_ops = debug_module.install({
  create_record = record_ops.create_record,
  ensure_squirrel_force = ensure_squirrel_force,
  spawn_position_near_anchor = population_ops.spawn_position_near_anchor,
  remove_record = record_ops.remove_record,
  choose_belt_item = item_choice.choose_belt_item,
  start_belt_block = belt_theft.start_belt_block,
  advance_belt_ride = belt_ops.advance_belt_ride,
  perform_belt_theft = belt_theft.perform_belt_theft,
  find_local_target = targeting.find_local_target,
  find_excursion_target = targeting.find_excursion_target,
  inventory_total_count = stash_ops.inventory_total_count,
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
