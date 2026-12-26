-- A squirrel visits a feeder and eats nuts there. Eating is not theft.

local constants = require("scripts.constants")
local feeder_inventory = require("scripts.feeders.inventory")
local regions = require("scripts.regions.module")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local variant_ops = require("scripts.squirrels.variant")

local get_inventory = feeder_inventory.get_inventory
local get_nut_count = feeder_inventory.get_nut_count
local send_home = modes.send_home
local stop_activity = modes.stop_activity
local stop_entity = movement_ops.stop_entity
local region_report = state_ops.region_report
local resolve_target_reference = target_ops.resolve_target_reference
local serialize_target = target_ops.serialize_target
local ensure_entity_variant = variant_ops.ensure_entity_variant

---@param report RegionReport?
local function feeder_nibble_target(report)
  local habitat_pressure = report and report.habitat_pressure or 0
  return math.max(1, 1 + math.floor(habitat_pressure / 35))
end

-- Can replace the entity, so callers must read record.entity afterwards.
local function start_feeder_visit(record, entity, feeder_entity, tick)
  entity = ensure_entity_variant(record, constants.names.squirrel) or entity
  local report = region_report(record.surface_index, record.region_x, record.region_y, tick)

  stop_activity(record)
  record.mode = "blocking"
  record.intent = "feed"
  record.target = serialize_target(feeder_entity, "feeder", constants.names.nut, 1)
  record.feeder_nibbles_remaining = feeder_nibble_target(report)
  record.destination = nil
  record.arrival_distance = nil
  record.blocking_until_tick = tick + constants.squirrel_feeder_visit_duration
  record.action_due_tick = tick
  record.next_decision_tick = tick + constants.squirrel_decision_interval
  stop_entity(entity)
end

-- One step of a visit: the squirrel eats one nut and waits, or it goes home. Call it when the action is due.
local function perform_feeder_visit(record, entity, tick)
  local feeder = resolve_target_reference(record.surface_index, record.target)
  local nibbles = record.feeder_nibbles_remaining or 0
  if
    not feeder
    or nibbles <= 0
    or get_nut_count(feeder) <= 0
    or tick >= (record.blocking_until_tick or tick)
  then
    send_home(record, entity, tick)
    return
  end

  get_inventory(feeder).remove({name = constants.names.nut, count = 1})
  regions.mark_dirty(record.surface_index, feeder.position)
  record.feeder_nibbles_remaining = nibbles - 1
  if nibbles <= 1 then
    send_home(record, entity, tick)
    return
  end

  record.action_due_tick = tick + constants.squirrel_feeder_nibble_interval
  stop_entity(entity)
end

return {
  start_feeder_visit = start_feeder_visit,
  perform_feeder_visit = perform_feeder_visit
}
