-- Public read views of a squirrel: the squirrel snapshot and the selection
-- overlay state. The squirrels package exports both.

local constants = require("scripts.constants")
local position_ops = require("scripts.squirrels.position")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")
local state_ops = require("scripts.squirrels.state")

local squirrel_state_for_region = state_ops.squirrel_state_for_region
local resolve_entity_reference = target_ops.resolve_entity_reference
local clone_position = position_ops.clone
local get_squirrel_store = storage_ops.get_squirrel_store
local get_entity_squirrel_index = storage_ops.get_entity_squirrel_index

local M = {}

function M.install(deps)
  local is_squirrel_entity = deps.is_squirrel_entity
  local state_local_target_radius = deps.state_local_target_radius
  local state_wander_distance = deps.state_wander_distance

  local view = {}

  function view.snapshot(squirrel_id)
    local record = get_squirrel_store()[squirrel_id]
    local entity = record and resolve_entity_reference(record.entity) or nil
    if not (record and entity and entity.valid) then
      return nil
    end

    return {
      squirrel_id = squirrel_id,
      surface_index = record.surface_index,
      region_x = record.region_x,
      region_y = record.region_y,
      entity_name = entity.name,
      position = clone_position(entity.position),
      home_position = clone_position(record.home_position),
      mode = record.mode,
      intent = record.intent,
      destination = record.destination and clone_position(record.destination) or nil,
      belt_riding = record.belt_ride ~= nil,
      belt_pose_render = entity.name == constants.names.squirrel_sitting,
      feared_player_index = record.feared_player_index,
      fear_until_tick = record.fear_until_tick,
      fear_position = record.fear_position and clone_position(record.fear_position) or nil,
      render_sprite = record.render_id and record.render_id.valid or false,
      render_count = record.render_count_id and record.render_count_id.valid or false,
      carrying = record.carrying and {
        name = record.carrying.name,
        count = record.carrying.count
      } or nil
    }
  end

  function view.selection_overlay_state(entity, tick)
    if not is_squirrel_entity(entity) then
      return nil
    end

    local squirrel_id = entity.unit_number and get_entity_squirrel_index()[entity.unit_number] or nil
    local record = squirrel_id and get_squirrel_store()[squirrel_id] or nil
    if not record then
      return nil
    end

    local state, report = squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick or game.tick)
    local local_radius = state_local_target_radius(state)
    if not local_radius then
      return nil
    end

    local belt_interest_radius = state_wander_distance(state, report) + local_radius

    return {
      squirrel_id = squirrel_id,
      state = state,
      radius = local_radius,
      local_radius = local_radius,
      belt_interest_radius = belt_interest_radius,
      region_x = record.region_x,
      region_y = record.region_y,
      mode = record.mode,
      habitat_pressure = report and report.habitat_pressure or nil,
      home_position = clone_position(record.home_position)
    }
  end

  return view
end

return M
