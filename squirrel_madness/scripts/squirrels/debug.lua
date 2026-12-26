local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local position_ops = require("scripts.squirrels.position")
local storage_ops = require("scripts.squirrels.storage")
local render_ops = require("scripts.squirrels.render")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")

local M = {}

---@class SquirrelDebugDeps
---@field create_record fun(entity: LuaEntity, home_position: MapPosition, region_x: integer, region_y: integer, tick: integer): SquirrelRecord?
---@field ensure_squirrel_force fun(): LuaForce
---@field spawn_position_near_anchor fun(surface: LuaSurface, anchor: MapPosition, radius: number?, force: LuaForce, minimum_player_distance: number?): MapPosition?
---@field remove_record fun(squirrel_id: integer)
---@field choose_belt_item fun(entity: LuaEntity, preferred_item_name: string?, allow_empty: boolean?, quality: string?): SquirrelTarget?
---@field start_belt_block fun(record: SquirrelRecord, entity: LuaEntity, belt_entity: LuaEntity, tick: integer): LuaEntity
---@field advance_belt_ride fun(record: SquirrelRecord, entity: LuaEntity, tick: integer): boolean
---@field perform_belt_theft fun(record: SquirrelRecord, entity: LuaEntity, tick: integer)
---@field find_local_target fun(record: SquirrelRecord, state: SquirrelState, report: RegionReport?, tick: integer, origin_position: MapPosition): SquirrelTarget?, SquirrelIntent?
---@field find_excursion_target fun(record: SquirrelRecord, state: SquirrelState, report: RegionReport?, tick: integer, origin_position: MapPosition): SquirrelTarget?, SquirrelIntent?
---@field inventory_total_count fun(inventory: LuaInventory?): integer
---@field item_desirability fun(item_name: string): number
---@field on_tick fun(tick: integer)
---@field snapshot fun(squirrel_id: integer): SquirrelSnapshot?

---@class SquirrelDebugTarget
---@field target_type SquirrelTargetType
---@field item_name string?
---@field count integer
---@field position MapPosition.struct

---@class SquirrelTargetReport
---@field state SquirrelState
---@field local_target SquirrelDebugTarget?
---@field local_intent SquirrelIntent?
---@field excursion_target SquirrelDebugTarget?
---@field excursion_intent SquirrelIntent?
---@field chosen_target SquirrelDebugTarget?

---@class SquirrelReportEntry
---@field squirrel_id integer
---@field entity_name string
---@field state SquirrelState
---@field mode SquirrelMode
---@field intent SquirrelIntent?
---@field region_x integer
---@field region_y integer
---@field carrying string? the name of the item
---@field stash_id integer?
---@field belt_riding boolean
---@field position MapPosition.struct
---@field home_position MapPosition.struct
---@field last_action_tick integer

---@class StashReportEntry
---@field stash_id integer
---@field region_x integer
---@field region_y integer
---@field position MapPosition.struct
---@field item_count integer

---@class SquirrelDebugReport
---@field squirrels SquirrelReportEntry[]
---@field stashes StashReportEntry[]
---@field tick integer

---@param deps SquirrelDebugDeps
---@return SquirrelDebug
function M.install(deps)
  ---@class SquirrelDebug
  local debug = {}

  ---@param squirrel_id integer
  ---@return SquirrelRecord?
  local function get_squirrel_record(squirrel_id)
    return storage_ops.get_squirrel_store()[squirrel_id]
  end

  ---@param target SquirrelTarget?
  ---@return SquirrelDebugTarget?
  local function serialize_debug_target(target)
    if not target then
      return nil
    end

    return {
      target_type = target.target_type,
      item_name = target.item_name,
      count = target.count,
      position = position_ops.clone(target.position)
    }
  end

  ---@param surface_index integer?
  ---@return integer
  function debug.debug_clear_surface(surface_index)
    local destroyed = 0

    for squirrel_id, record in pairs(storage_ops.get_squirrel_store()) do
      if not surface_index or record.surface_index == surface_index then
        local entity = target_ops.resolve_entity_reference(record.entity)

        if entity and entity.valid then
          render_ops.destroy_render(record)
          entity.destroy()
          destroyed = destroyed + 1
        end

        deps.remove_record(squirrel_id)
      end
    end

    return destroyed
  end

  ---@param surface_index integer
  ---@param squirrel_id integer
  ---@param position MapPosition
  ---@param tick integer?
  ---@return SquirrelSnapshot?
  function debug.debug_force_belt_sit(surface_index, squirrel_id, position, tick)
    local surface = game.surfaces[surface_index]
    local record = get_squirrel_record(squirrel_id)
    local entity = record and target_ops.resolve_entity_reference(record.entity) or nil
    if not (surface and entity and entity.valid and record) then
      return nil
    end

    local belt = surface.find_entities_filtered({
      position = position,
      type = {"transport-belt", "underground-belt", "splitter"},
      limit = 1
    })[1]
    if not (belt and belt.valid) then
      return nil
    end

    local current_tick = tick or game.tick
    record.target = deps.choose_belt_item(belt, record.last_loot_name, true)
    if not record.target then
      return nil
    end

    record.intent = "inspect"
    entity.teleport(belt.position)
    entity = deps.start_belt_block(record, entity, belt, current_tick) or target_ops.resolve_entity_reference(record.entity) or entity
    deps.advance_belt_ride(record, entity, current_tick)

    return deps.snapshot(squirrel_id)
  end

  ---@param surface_index integer
  ---@param squirrel_id integer
  ---@param position MapPosition
  ---@param tick integer?
  ---@return SquirrelSnapshot?
  function debug.debug_force_single_belt_grab(surface_index, squirrel_id, position, tick)
    local surface = game.surfaces[surface_index]
    local record = get_squirrel_record(squirrel_id)
    local entity = record and target_ops.resolve_entity_reference(record.entity) or nil
    if not (surface and entity and entity.valid and record) then
      return nil
    end

    local belt = surface.find_entities_filtered({
      position = position,
      type = {"transport-belt", "underground-belt", "splitter"},
      limit = 1
    })[1]
    if not (belt and belt.valid) then
      return nil
    end

    local current_tick = tick or game.tick
    record.target = deps.choose_belt_item(belt, record.last_loot_name)
    if not record.target then
      return nil
    end

    entity.teleport(belt.position)
    entity = deps.start_belt_block(record, entity, belt, current_tick) or target_ops.resolve_entity_reference(record.entity) or entity
    deps.advance_belt_ride(record, entity, current_tick)
    deps.perform_belt_theft(record, entity, current_tick)

    return deps.snapshot(squirrel_id)
  end

  ---@param duration integer
  ---@param start_tick integer?
  ---@return SquirrelDebugReport
  function debug.debug_advance_runtime(duration, start_tick)
    local final_tick = start_tick or game.tick

    for _ = 1, duration do
      final_tick = final_tick + 1
      deps.on_tick(final_tick)
    end

    return debug.debug_report(nil, final_tick)
  end

  ---@param squirrel_id integer
  ---@param tick integer?
  ---@return SquirrelTargetReport?
  function debug.debug_target_for_squirrel(squirrel_id, tick)
    local record = get_squirrel_record(squirrel_id)
    if not record then
      return nil
    end

    local current_tick = tick or game.tick
    local entity = target_ops.resolve_entity_reference(record.entity)
    if not (entity and entity.valid) then
      return nil
    end

    local state, report = state_ops.squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, current_tick, true)
    local local_target, local_intent = deps.find_local_target(record, state, report, current_tick, entity.position)
    local excursion_target, excursion_intent = deps.find_excursion_target(record, state, report, current_tick, entity.position)
    local chosen_target = local_target or excursion_target

    return {
      state = state,
      local_target = serialize_debug_target(local_target),
      local_intent = local_intent,
      excursion_target = serialize_debug_target(excursion_target),
      excursion_intent = excursion_intent,
      chosen_target = serialize_debug_target(chosen_target)
    }
  end

  ---@param surface_index integer?
  ---@param tick integer?
  ---@return SquirrelDebugReport
  function debug.debug_report(surface_index, tick)
    local report = {
      squirrels = {},
      stashes = {}
    }

    for squirrel_id, record in pairs(storage_ops.get_squirrel_store()) do
      if not surface_index or record.surface_index == surface_index then
        local entity = target_ops.resolve_entity_reference(record.entity)
        if entity and entity.valid then
          report.squirrels[#report.squirrels + 1] = {
            squirrel_id = squirrel_id,
            entity_name = entity.name,
            state = record.state,
            mode = record.mode,
            intent = record.intent,
            region_x = record.region_x,
            region_y = record.region_y,
            carrying = record.carrying and record.carrying.name or nil,
            stash_id = record.stash_id,
            belt_riding = record.belt_ride ~= nil,
            position = position_ops.clone(entity.position),
            home_position = position_ops.clone(record.home_position),
            last_action_tick = record.last_action_tick
          }
        end
      end
    end

    for current_surface_index, stashes in pairs(storage.squirrel_stashes or {}) do
      if not surface_index or current_surface_index == surface_index then
        for stash_id, stash in pairs(stashes) do
          local entity = target_ops.resolve_entity_reference(stash.entity)
          if entity and entity.valid then
            local inventory = entity.get_inventory(defines.inventory.chest)
            report.stashes[#report.stashes + 1] = {
              stash_id = stash_id,
              region_x = stash.region_x,
              region_y = stash.region_y,
              position = position_ops.clone(entity.position),
              item_count = deps.inventory_total_count(inventory)
            }
          end
        end
      end
    end

    table.sort(report.squirrels, function(left, right)
      return left.squirrel_id < right.squirrel_id
    end)
    table.sort(report.stashes, function(left, right)
      return left.stash_id < right.stash_id
    end)

    report.tick = tick or game.tick
    return report
  end

  ---@param surface_index integer
  ---@param position MapPosition
  ---@param tick integer?
  ---@return SquirrelState
  function debug.debug_state_for_position(surface_index, position, tick)
    local coord = regions.position_to_region_coord(position)
    local state = state_ops.squirrel_state_for_region(surface_index, coord.x, coord.y, tick or game.tick, true)
    return state
  end

  ---@param item_name string
  ---@return number
  function debug.debug_item_desirability(item_name)
    return deps.item_desirability(item_name)
  end

  ---@param surface_index integer
  ---@param position MapPosition
  ---@return integer
  function debug.debug_belt_block_count(surface_index, position)
    local surface = game.surfaces[surface_index]
    if not surface then
      return 0
    end

    local belt = surface.find_entities_filtered({
      position = position,
      type = {"transport-belt", "underground-belt", "splitter"},
      limit = 1
    })[1]
    if not (belt and belt.valid) then
      return 0
    end

    return storage_ops.get_belt_block_counts()[target_ops.target_key(belt)] or 0
  end

  ---@param surface_index integer
  ---@param position MapPosition
  ---@param tick integer?
  ---@return integer?
  function debug.debug_spawn_squirrel(surface_index, position, tick)
    local surface = game.surfaces[surface_index]
    if not surface then
      return nil
    end

    local squirrel_force = deps.ensure_squirrel_force()
    local spawn_position = deps.spawn_position_near_anchor(surface, position, 16, squirrel_force)
    if not spawn_position then
      return nil
    end

    local entity = surface.create_entity({
      name = constants.names.squirrel,
      position = spawn_position,
      force = squirrel_force,
      create_build_effect_smoke = false,
      spawn_decorations = false
    })

    if not (entity and entity.valid) then
      return nil
    end

    local coord = regions.position_to_region_coord(spawn_position)
    local record = deps.create_record(entity, spawn_position, coord.x, coord.y, tick or game.tick)
    return record and record.squirrel_id or nil
  end

  return debug
end

return M
