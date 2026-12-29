local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local decisions = require("scripts.squirrels.decisions")
local flee = require("scripts.squirrels.flee")
local storage_ops = require("scripts.squirrels.storage")
local lifecycle = require("scripts.squirrels.lifecycle")
local stash_ops = require("scripts.squirrels.stash")
local belt_ops = require("scripts.squirrels.belt")
local belt_theft = require("scripts.squirrels.belt_theft")
local debug_ops = require("scripts.squirrels.debug")
local view_ops = require("scripts.squirrels.view")
local population_ops = require("scripts.squirrels.population")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")
local cooldowns = require("scripts.squirrels.cooldowns")
local record_ops = require("scripts.squirrels.record")
local variant_ops = require("scripts.squirrels.variant")

local squirrels = {}
local HURT_SOUND = "squirrel-madness-angry-squeak"

squirrels.is_squirrel_entity = record_ops.is_squirrel_entity

squirrels.squirrel_id_for_entity = record_ops.id_for_entity

-- For a stash that another mod cloned. It belongs to the region where it stands.
---@param entity LuaEntity
function squirrels.register_cloned_stash(entity)
  local coord = regions.position_to_region_coord(entity.position)
  stash_ops.register_stash(entity, coord.x, coord.y)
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

squirrels.ensure_population_in_region = population_ops.ensure_population_in_region
squirrels.seed_chunk_population = population_ops.seed_chunk_population
squirrels.relocate_squirrel = population_ops.relocate

---@param tick integer
local function remove_vanished_squirrels(tick)
  storage.squirrel_last_cleanup_tick = storage.squirrel_last_cleanup_tick or 0
  if tick < (storage.squirrel_last_cleanup_tick + constants.squirrel_cleanup_interval) then
    return
  end

  storage.squirrel_last_cleanup_tick = tick

  for _, record in pairs(storage_ops.get_squirrel_store()) do
    if not target_ops.resolve_entity_reference(record.entity) then
      lifecycle.remove_vanished(record)
    end
  end
end

-- For surfaces that are gone: the loot goes with them.
---@param is_gone fun(surface_index: integer): boolean
function squirrels.remove_records_by_surface(is_gone)
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    if is_gone(record.surface_index) then
      lifecycle.discard(record)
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

-- A fleeing squirrel moves on in every tick, and before the regions change. The other squirrels wait
-- for the update interval, and a squirrel whose fear has just ended can be updated again in the same tick.
---@param tick integer
function squirrels.on_tick(tick)
  belt_ops.advance_active_belt_riders(tick)
  belt_theft.update_theft_poses(tick)
  remove_vanished_squirrels(tick)
  update_each_squirrel(decisions.update_fleeing_squirrel, tick)

  if tick % constants.squirrel_update_interval == 0 then
    population_ops.update(tick)
    stash_ops.cleanup_empty_stashes()
    update_each_squirrel(decisions.update_squirrel, tick)
  end
end

---@param entity LuaEntity?
---@param tick integer?
function squirrels.on_squirrel_removed(entity, tick)
  if not record_ops.is_squirrel_entity(entity) then
    return
  end

  local record = record_ops.for_entity(entity)
  if record then
    lifecycle.remove_killed(record, entity)
  end

  local coord = regions.position_to_region_coord(entity.position)
  state_ops.get_region_activity(entity.surface.index, coord.x, coord.y).grief_until_tick =
    (tick or game.tick) + constants.squirrel_grief_duration
end

-- The squirrel's reaction to rough handling or a step by player: it flees and squeaks.
-- Returns the squirrel's current entity, which can differ from entity after a change of the variant.
---@param entity LuaEntity
---@param tick integer?
---@param player LuaPlayer
---@return LuaEntity
function squirrels.on_hurt(entity, tick, player)
  local record = record_ops.for_entity(entity)
  if record then
    flee.scare(record, entity, player, tick or game.tick)
  end

  local active_entity = record and record.entity or entity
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

-- The squirrel reacts to a step of player on it. The player moves onto it again
-- with each tile, so a squirrel that player has just scared does not react.
---@param entity LuaEntity
---@param tick integer
---@param player LuaPlayer
function squirrels.on_step(entity, tick, player)
  local record = record_ops.for_entity(entity)
  if not (record and flee.was_just_scared_by(record, player, tick)) then
    squirrels.on_hurt(entity, tick, player)
  end
end

---@param squirrel_id integer?
---@return LuaEntity?
function squirrels.entity_for_squirrel_id(squirrel_id)
  local _, entity = storage_ops.find_squirrel(squirrel_id)
  return entity
end

squirrels.snapshot = view_ops.snapshot
squirrels.selection_overlay_state = view_ops.selection_overlay_state

---@param duration integer
---@param start_tick integer?
---@return SquirrelDebugReport
function squirrels.debug_advance_runtime(duration, start_tick)
  local final_tick = start_tick or game.tick

  for _ = 1, duration do
    final_tick = final_tick + 1
    squirrels.on_tick(final_tick)
  end

  return debug_ops.debug_report(nil, final_tick)
end

squirrels.debug_spawn_squirrel = debug_ops.debug_spawn_squirrel
squirrels.debug_clear_surface = debug_ops.debug_clear_surface
squirrels.debug_force_belt_sit = debug_ops.debug_force_belt_sit
squirrels.debug_force_single_belt_grab = debug_ops.debug_force_single_belt_grab
squirrels.debug_target_for_squirrel = debug_ops.debug_target_for_squirrel
squirrels.debug_report = debug_ops.debug_report
squirrels.debug_state_for_position = debug_ops.debug_state_for_position
squirrels.debug_item_desirability = debug_ops.debug_item_desirability
squirrels.debug_belt_block_count = debug_ops.debug_belt_block_count

return squirrels
