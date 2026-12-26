local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local relocation = require("scripts.relocation")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")
local retaliation = require("scripts.retaliation.module")
local position_util = require("scripts.util.position")
local technologies = require("scripts.util.technologies")

local module = {}

---@alias IncidentKind "death"|"rough-handling"|"relocation"

-- What a relocation adds to its incident.
---@class RelocationDetails
---@field destination_region_x integer
---@field destination_region_y integer
---@field destination_position MapPosition.struct
---@field destination_forest_health number
---@field destination_squirrel_trust number
---@field destination_habitat_pressure number
---@field destination_tree_mass number
---@field destination_score number

---@class IncidentDetails
---@field entity LuaEntity? the squirrel; needed for rough handling
---@field squirrel_id integer? needed for a relocation

---@class Incident
---@field incident_id integer
---@field surface_index integer
---@field player_index integer
---@field kind IncidentKind
---@field tick integer
---@field region_x integer
---@field region_y integer
---@field position MapPosition.struct
---@field marker_position MapPosition.struct
---@field message_key string
---@field severity number? nil for a relocation
---@field retaliation_level number? only of a death
---@field revenge_source RevengeSource? only of a death
---@field destination_region_x integer?
---@field destination_region_y integer?
---@field destination_position MapPosition.struct?
---@field destination_forest_health number?
---@field destination_squirrel_trust number?
---@field destination_habitat_pressure number?
---@field destination_tree_mass number?
---@field destination_score number?

---@return table<integer, Incident>
local function get_squirrel_incidents()
  storage.squirrel_incidents = storage.squirrel_incidents or {}
  return storage.squirrel_incidents
end

---@return integer
local function next_squirrel_incident_id()
  storage.next_squirrel_incident_id = storage.next_squirrel_incident_id or 1
  local incident_id = storage.next_squirrel_incident_id
  storage.next_squirrel_incident_id = incident_id + 1
  return incident_id
end

---@param surface LuaSurface
---@param position MapPosition
---@param player_index integer
---@param kind IncidentKind
---@param tick integer
---@param extra RelocationDetails?
---@return Incident
local function record(surface, position, player_index, kind, tick, extra)
  local incident_id = next_squirrel_incident_id()
  local coord = regions.position_to_region_coord(position)
  local incident = {
    incident_id = incident_id,
    surface_index = surface.index,
    player_index = player_index,
    kind = kind,
    tick = tick,
    region_x = coord.x,
    region_y = coord.y,
    position = position_util.clone(position),
    marker_position = position_util.clone(position)
  }

  -- A relocation needs the destination keys in extra, as relocate builds them.
  if kind == "relocation" then
    incident.message_key = "message.squirrel-madness-relocation-success"
    incident.destination_region_x = extra.destination_region_x
    incident.destination_region_y = extra.destination_region_y
    incident.destination_position = position_util.clone(extra.destination_position)
    incident.destination_forest_health = extra.destination_forest_health
    incident.destination_squirrel_trust = extra.destination_squirrel_trust
    incident.destination_habitat_pressure = extra.destination_habitat_pressure
    incident.destination_tree_mass = extra.destination_tree_mass
    incident.destination_score = extra.destination_score
  else
    incident.severity = kind == "death" and constants.retaliation_death_severity or constants.retaliation_step_severity
    incident.message_key = kind == "death"
      and "message.squirrel-madness-squirrel-killed-warning"
      or "message.squirrel-madness-squirrel-harmed-warning"
  end

  get_squirrel_incidents()[incident_id] = incident
  return incident
end

-- Returns true when player_index handled entity roughly inside the cooldown
-- window. Otherwise starts a new window and returns false.
---@param entity LuaEntity
---@param player_index integer
---@param tick integer
---@return boolean
local function rough_handling_on_cooldown(entity, player_index, tick)
  local squirrel_damage_attribution = storage.squirrel_damage_attribution
  local cooldown_key = entity.unit_number .. ":" .. player_index
  local last_tick = squirrel_damage_attribution[cooldown_key] or 0
  if tick < (last_tick + constants.squirrel_damage_attribution_cooldown) then
    return true
  end

  squirrel_damage_attribution[cooldown_key] = tick
  return false
end

-- Only the debug commands read old incidents. The retaliation keeps its own list.
---@param tick integer
function module.forget_expired_incidents(tick)
  local squirrel_incidents = get_squirrel_incidents()
  for incident_id, incident in pairs(squirrel_incidents) do
    if incident.tick < tick - constants.retaliation_window then
      squirrel_incidents[incident_id] = nil
    end
  end
end

-- Removes the cooldown windows that are over.
---@param tick integer
function module.forget_expired_rough_handling(tick)
  local squirrel_damage_attribution = storage.squirrel_damage_attribution
  for cooldown_key, last_tick in pairs(squirrel_damage_attribution) do
    if tick >= last_tick + constants.squirrel_damage_attribution_cooldown then
      squirrel_damage_attribution[cooldown_key] = nil
    end
  end
end

-- Moves the squirrel squirrel_id from position to the best destination region,
-- notes the relocation for the origin and destination regions, records the
-- incident, marks the destination and tells player. Returns the incident, or
-- nil when no destination takes the squirrel.
---@param surface LuaSurface
---@param position MapPosition
---@param player LuaPlayer
---@param tick integer
---@param squirrel_id integer
---@return Incident?
local function relocate(surface, position, player, tick, squirrel_id)
  local destination, candidates = relocation.find_destination(surface, position, tick)
  if not destination then
    player.print({"message.squirrel-madness-relocation-no-destination"})
    return nil
  end

  local result = squirrels.relocate_squirrel(squirrel_id, destination.region_x, destination.region_y, tick)
  if not result then
    player.print({"message.squirrel-madness-relocation-no-destination"})
    return nil
  end

  regions.note_successful_relocation(surface.index, position, 1, tick, result.position)

  local incident = record(surface, position, player.index, "relocation", tick, {
    destination_region_x = destination.region_x,
    destination_region_y = destination.region_y,
    destination_position = result.position,
    destination_forest_health = destination.forest_health,
    destination_squirrel_trust = destination.squirrel_trust,
    destination_habitat_pressure = destination.habitat_pressure,
    destination_tree_mass = destination.tree_mass,
    destination_score = destination.score
  })

  retaliation.notify_relocation(player, squirrel_id, incident)
  player.print({
    incident.message_key,
    destination.region_x,
    destination.region_y
  })
  player.print({
    "message.squirrel-madness-relocation-success-detail",
    destination.forest_health,
    destination.squirrel_trust,
    destination.habitat_pressure,
    destination.tree_mass,
    #candidates
  })

  return incident
end

-- The incident entry point for kills ("death"), rough handling
-- ("rough-handling") and relocations ("relocation") by player at a surface and
-- position. Notes the region, records the incident, escalates retaliation for a
-- kill and notifies retaliation. Rough handling needs extra.entity, the
-- squirrel: it is ignored inside the cooldown window, and otherwise the
-- squirrel reacts to the hurt and the incident is placed at the squirrel's
-- position after the reaction. A relocation needs extra.squirrel_id and the
-- squirrel's position; it moves the squirrel and tells player the result. A
-- kill is noted in the region even when player is nil, as a kill by a player
-- index without a player; then no incident is recorded.
-- Returns the incident, or nil when nothing was reported.
---@param kind IncidentKind
---@param surface LuaSurface
---@param position MapPosition
---@param player LuaPlayer?
---@param tick integer
---@param extra IncidentDetails?
---@return Incident?
function module.report(kind, surface, position, player, tick, extra)
  if kind == "death" then
    regions.note_squirrel_death(surface.index, position, 1, tick)
  end

  if not (player and player.valid) then
    return nil
  end

  if kind == "relocation" then
    local squirrel_id = extra and extra.squirrel_id
    if not squirrel_id then
      return nil
    end

    return relocate(surface, position, player, tick, squirrel_id)
  end

  local player_index = player.index

  if kind == "rough-handling" then
    local entity = extra and extra.entity
    if not squirrels.is_squirrel_entity(entity) then
      return nil
    end

    if rough_handling_on_cooldown(entity, player_index, tick) then
      return nil
    end

    regions.note_rough_handling(surface.index, position, 1, tick)
    local active_entity = squirrels.on_hurt(entity, tick, player)
    selection.squirrel.clear_player(player)
    surface = active_entity.surface
    position = active_entity.position
  end

  local incident = record(surface, position, player_index, kind, tick)

  if kind == "death" then
    local escalation = retaliation.escalate(incident)
    incident.retaliation_level = escalation.retaliation_level
    incident.revenge_source = escalation.revenge_source
    incident.marker_position = incident.revenge_source and incident.revenge_source.position or incident.marker_position
  end

  retaliation.notify(surface, player.force --[[@as LuaForce]], player_index, incident)
  return incident
end

---@param player LuaPlayer
---@param tick integer
---@return Incident?
function module.relocate_selected_squirrel(player, tick)
  if not technologies.force_has_technology(player.force --[[@as LuaForce]], constants.technologies.wildlife_relocation) then
    player.print({"message.squirrel-madness-relocation-required"})
    return nil
  end

  local squirrel_entity = selection.squirrel.current(player)
  if not squirrel_entity then
    player.print({"message.squirrel-madness-relocation-no-selection"})
    return nil
  end

  local squirrel_id = squirrels.squirrel_id_for_entity(squirrel_entity)
  if not squirrel_id then
    player.print({"message.squirrel-madness-relocation-no-selection"})
    return nil
  end

  local snapshot = squirrels.snapshot(squirrel_id)
  if not snapshot then
    player.print({"message.squirrel-madness-relocation-no-selection"})
    return nil
  end

  return module.report("relocation", player.surface, snapshot.position, player, tick, {squirrel_id = squirrel_id})
end

return module
