-- Public read views of a squirrel: the squirrel snapshot and the selection
-- overlay state. The squirrels package exports both.

local constants = require("scripts.constants")
local intent_ops = require("scripts.squirrels.intent")
local position_ops = require("scripts.squirrels.position")
local record_ops = require("scripts.squirrels.record")
local render_ops = require("scripts.squirrels.render")
local storage_ops = require("scripts.squirrels.storage")
local state_ops = require("scripts.squirrels.state")

local M = {}

---@class SquirrelSnapshot
---@field squirrel_id integer
---@field surface_index integer
---@field region_x integer
---@field region_y integer
---@field entity_name string
---@field position MapPosition.struct
---@field home_position MapPosition.struct
---@field mode SquirrelMode
---@field intent SquirrelIntent?
---@field destination MapPosition.struct?
---@field belt_riding boolean
---@field belt_pose_render boolean
---@field feared_player_index integer?
---@field fear_until_tick integer?
---@field fear_position MapPosition.struct?
---@field render_sprite boolean whether the item icon is there
---@field render_count boolean whether the item count is there
---@field carrying {name: string, count: integer}?

---@class SquirrelOverlayState
---@field squirrel_id integer
---@field state SquirrelState
---@field radius number
---@field local_radius number
---@field belt_interest_radius number
---@field region_x integer
---@field region_y integer
---@field mode SquirrelMode
---@field habitat_pressure number?
---@field home_position MapPosition.struct

---@param record SquirrelRecord
---@return {name: string, count: integer}?
local function carried_item(record)
  local items = render_ops.visible_items(record)
  return items and {name = items.name, count = items.count}
end

---@param squirrel_id integer
---@return SquirrelSnapshot?
function M.snapshot(squirrel_id)
  local record, entity = storage_ops.find_squirrel(squirrel_id)
  if not (record and entity) then
    return nil
  end

  return {
    squirrel_id = squirrel_id,
    surface_index = record.surface_index,
    region_x = record.region_x,
    region_y = record.region_y,
    entity_name = entity.name,
    position = position_ops.clone(entity.position),
    home_position = position_ops.clone(record.home_position),
    mode = record.mode,
    intent = record.intent,
    destination = record.destination and position_ops.clone(record.destination) or nil,
    belt_riding = record.belt_ride ~= nil,
    belt_pose_render = entity.name == constants.names.squirrel_sitting,
    feared_player_index = record.feared_player_index,
    fear_until_tick = record.fear_until_tick,
    fear_position = record.fear_position and position_ops.clone(record.fear_position) or nil,
    render_sprite = record.render_id and record.render_id.valid or false,
    render_count = record.render_count_id and record.render_count_id.valid or false,
    carrying = carried_item(record)
  }
end

---@param entity LuaEntity?
---@param tick integer?
---@return SquirrelOverlayState?
function M.selection_overlay_state(entity, tick)
  local record = record_ops.for_entity(entity)
  if not record then
    return nil
  end

  local state, report = state_ops.squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, tick or game.tick)
  local local_radius = intent_ops.state_local_target_radius(state)
  if not local_radius then
    return nil
  end

  local belt_interest_radius = intent_ops.state_wander_distance(state, report) + local_radius

  return {
    squirrel_id = record.squirrel_id,
    state = state,
    radius = local_radius,
    local_radius = local_radius,
    belt_interest_radius = belt_interest_radius,
    region_x = record.region_x,
    region_y = record.region_y,
    mode = record.mode,
    habitat_pressure = report and report.habitat_pressure or nil,
    home_position = position_ops.clone(record.home_position)
  }
end

return M
