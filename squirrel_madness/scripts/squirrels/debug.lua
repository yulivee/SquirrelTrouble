local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local position_ops = require("scripts.squirrels.position")
local storage_ops = require("scripts.squirrels.storage")
local render_ops = require("scripts.squirrels.render")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")

local M = {}

function M.install(deps)
  local debug = {}

  local function get_squirrel_record(squirrel_id)
    return storage_ops.get_squirrel_store()[squirrel_id]
  end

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

  function debug.debug_advance_runtime(duration, start_tick)
    local final_tick = start_tick or game.tick

    for _ = 1, duration do
      final_tick = final_tick + 1
      deps.on_tick(final_tick)
    end

    return debug.debug_report(nil, final_tick)
  end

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

  function debug.debug_state_for_position(surface_index, position, tick)
    local coord = regions.position_to_region_coord(position)
    local state = state_ops.squirrel_state_for_region(surface_index, coord.x, coord.y, tick or game.tick, true)
    return state
  end

  function debug.debug_item_desirability(item_name)
    return deps.item_desirability(item_name)
  end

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
