local constants = require("scripts.constants")
local lifecycle = require("scripts.selection.lifecycle")
local math2d = require("math2d")
local regions = require("scripts.regions.module")
local technologies = require("scripts.util.technologies")

---@class SurveySelectionState : SelectionState
---@field powered boolean?
---@field region_count integer
---@field member_regions ClusterMember[]
---@field exact_radius number
---@field tree_count integer
---@field forest_health number
---@field squirrel_unrest number
---@field squirrel_trust number
---@field habitat_pressure number

---@class SurveyRequest
---@field mode "research-required"|"exact"|"power-required"|"broad"
---@field anchor_position MapPosition
---@field station LuaEntity?
---@field source ("selected"|"nearby")?

---@param driver string
---@return LocalisedString
local function localized_driver(driver)
  return {"message.squirrel-madness-driver-" .. driver}
end

---@param labels LocalisedString[]
---@return LocalisedString
local function join_localized_labels(labels)
  if #labels == 0 then
    return {"message.squirrel-madness-no-dominant-forces"}
  end

  local joined = labels[1] --[[@as LocalisedString]]

  for index = 2, #labels do
    joined = {"", joined, ", ", labels[index]}
  end

  return joined
end

---@param player LuaPlayer
---@param region RegionReport
local function print_broad_region_report(player, region)
  local driver_labels = {}

  for _, driver in ipairs(region.drivers or {}) do
    driver_labels[#driver_labels + 1] = localized_driver(driver)
  end

  player.print({
    "message.squirrel-madness-region-broad-report",
    {"message.squirrel-madness-band-" .. region.forest_health_band},
    {"message.squirrel-madness-band-" .. region.squirrel_unrest_band},
    {"message.squirrel-madness-band-" .. region.squirrel_trust_band},
    {"message.squirrel-madness-band-" .. region.habitat_pressure_band}
  })
  player.print({
    "message.squirrel-madness-region-broad-forces",
    join_localized_labels(driver_labels)
  })
end

---@param player LuaPlayer
---@param cluster ClusterReport
local function print_cluster_report(player, cluster)
  player.print({
    "message.squirrel-madness-cluster-report",
    cluster.forest_health,
    {"message.squirrel-madness-band-" .. cluster.forest_health_band},
    cluster.squirrel_unrest,
    {"message.squirrel-madness-band-" .. cluster.squirrel_unrest_band},
    cluster.squirrel_trust,
    {"message.squirrel-madness-band-" .. cluster.squirrel_trust_band},
    cluster.habitat_pressure,
    {"message.squirrel-madness-band-" .. cluster.habitat_pressure_band}
  })
  player.print({
    "message.squirrel-madness-region-factors",
    cluster.tree_count,
    cluster.sapling_count,
    cluster.nut_tree_count,
    cluster.stocked_feeders,
    cluster.feeder_count,
    cluster.recent_tree_loss,
    cluster.rolling_pollution
  })
  player.print({
    "message.squirrel-madness-region-forces",
    cluster.canopy_score,
    cluster.nut_tree_bonus,
    cluster.stocked_feeder_bonus,
    cluster.reforestation_bonus,
    cluster.empty_feeder_penalty,
    cluster.recent_tree_loss_penalty,
    cluster.rolling_pollution_penalty,
    cluster.squirrel_death_penalty,
    cluster.rough_handling_penalty,
    cluster.relocation_bonus
  })
end


---@param cluster ClusterReport
---@return LocalisedString
local function survey_panel_driver_labels(cluster)
  local labels = {}

  for _, driver in ipairs(cluster.drivers or {}) do
    labels[#labels + 1] = localized_driver(driver)
  end

  return join_localized_labels(labels)
end

---@param entity LuaEntity?
---@return boolean?
local function is_powered_station(entity)
  return entity
    and entity.valid
    and entity.name == constants.names.survey_station
    and entity.energy
    and entity.energy > 0
end

---@param _ LuaPlayer
---@param station LuaEntity
---@param tick integer
---@return SelectionContent
local function describe_station(_, station, tick)
  local cluster = regions.get_forest_cluster_report_at_position(station.surface, station.position, tick)
  local powered = is_powered_station(station)
  local shapes = {}

  -- Draw the regions the report actually aggregates. This used to be a circle of
  -- survey_station_exact_radius (24 tiles), which is the range within which a player can trigger a
  -- survey, not the area being surveyed: a region is region_tile_span (64) tiles square and the report
  -- sums a whole cluster of them. Players could not tell which area the numbers described.
  for _, member in ipairs(cluster.member_regions or {}) do
    local area = regions.region_area(member.region_x, member.region_y)

    shapes[#shapes + 1] = {
      method = "draw_rectangle",
      params = {
        color = {r = 0.18, g = 0.42, b = 0.22, a = 0.10},
        filled = true,
        left_top = area.left_top,
        right_bottom = area.right_bottom
      }
    }
    shapes[#shapes + 1] = {
      method = "draw_rectangle",
      params = {
        color = {r = 0.52, g = 0.86, b = 0.68, a = 0.55},
        width = 2,
        filled = false,
        left_top = area.left_top,
        right_bottom = area.right_bottom
      }
    }
  end

  shapes[#shapes + 1] = {
    method = "draw_circle",
    params = {
      color = {r = 0.82, g = 0.94, b = 0.28, a = 0.95},
      radius = 1.2,
      width = 2,
      filled = false,
      target = station
    }
  }

  return {
    shapes = shapes,
    panel = {
      caption = {"entity-name.forest-survey-station"},
      width = 280,
      labels = {
        powered
          and {"gui.squirrel-madness-survey-panel-status-working"}
          or {"gui.squirrel-madness-survey-panel-status-unpowered"},
        {"gui.squirrel-madness-survey-panel-footprint"},
        {"gui.squirrel-madness-survey-panel-health", cluster.forest_health, {"message.squirrel-madness-band-" .. cluster.forest_health_band}},
        {"gui.squirrel-madness-survey-panel-unrest", cluster.squirrel_unrest, {"message.squirrel-madness-band-" .. cluster.squirrel_unrest_band}},
        {"gui.squirrel-madness-survey-panel-trust", cluster.squirrel_trust, {"message.squirrel-madness-band-" .. cluster.squirrel_trust_band}},
        {"gui.squirrel-madness-survey-panel-pressure", cluster.habitat_pressure, {"message.squirrel-madness-band-" .. cluster.habitat_pressure_band}},
        {"gui.squirrel-madness-survey-panel-observed", cluster.tree_count, cluster.nut_tree_count, cluster.sapling_count},
        {"gui.squirrel-madness-survey-panel-feeders", cluster.stocked_feeders, cluster.feeder_count},
        {"gui.squirrel-madness-survey-panel-forces", survey_panel_driver_labels(cluster)}
      }
    },
    state = {
      powered = powered,
      region_count = cluster.region_count,
      member_regions = cluster.member_regions,
      exact_radius = constants.survey_station_exact_radius,
      tree_count = cluster.tree_count,
      forest_health = cluster.forest_health,
      squirrel_unrest = cluster.squirrel_unrest,
      squirrel_trust = cluster.squirrel_trust,
      habitat_pressure = cluster.habitat_pressure
    }
  }
end

---@class SurveySelection : SelectionView
---@field state fun(player_index: integer): SurveySelectionState?
---@field show fun(player: LuaPlayer, entity: LuaEntity, tick: integer): SurveySelectionState?
local survey = lifecycle.new({
  storage_key = "survey_station_overlays",
  panel_name = "squirrel_madness_survey_station_panel",
  ---@param entity LuaEntity
  ---@return boolean
  matches = function(entity)
    return entity.name == constants.names.survey_station
  end,
  describe = describe_station
}) --[[@as SurveySelection]]

survey.is_powered_station = is_powered_station

---@param surface LuaSurface
---@param position MapPosition
---@param radius number
---@return LuaEntity?
function survey.find_nearest_station(surface, position, radius)
  local stations = surface.find_entities_filtered({
    area = {
      {position.x - radius, position.y - radius},
      {position.x + radius, position.y + radius}
    },
    name = constants.names.survey_station
  })

  local nearest
  local nearest_distance

  for _, station in ipairs(stations) do
    if station.valid then
      local distance = math2d.position.distance_squared(position, station.position)
      if not nearest or distance < nearest_distance then
        nearest = station
        nearest_distance = distance
      end
    end
  end

  return nearest
end

---@param force LuaForce
---@param surface LuaSurface
---@param position MapPosition
---@param selected_entity LuaEntity?
---@return SurveyRequest
function survey.resolve_request(force, surface, position, selected_entity)
  if not technologies.force_has_technology(force, constants.technologies.forest_surveying) then
    return {
      mode = "research-required",
      anchor_position = position
    }
  end

  if selected_entity and selected_entity.valid and selected_entity.name == constants.names.survey_station then
    return {
      mode = survey.is_powered_station(selected_entity) and "exact" or "power-required",
      anchor_position = selected_entity.position,
      station = selected_entity,
      source = "selected"
    }
  end

  local station = survey.find_nearest_station(surface, position, constants.survey_station_exact_radius)
  if station then
    return {
      mode = survey.is_powered_station(station) and "exact" or "power-required",
      anchor_position = station.position,
      station = station,
      source = "nearby"
    }
  end

  return {
    mode = "broad",
    anchor_position = position
  }
end

---@param player LuaPlayer
---@param result SurveyRequest
function survey.print_result(player, result)
  if result.mode == "research-required" then
    player.print({"message.squirrel-madness-forest-surveying-required"})
    return
  end

  if result.mode == "exact" then
    print_cluster_report(player, regions.get_forest_cluster_report_at_position(player.surface, result.anchor_position, game.tick))
    return
  end

  local region = regions.get_region_report_at_position(player.surface, result.anchor_position, {fresh = true})
  print_broad_region_report(player, region)

  if result.mode == "power-required" then
    player.print({"message.squirrel-madness-survey-power-required"})
  else
    player.print({"message.squirrel-madness-survey-exact-hint"})
  end
end

---@param player LuaPlayer?
function survey.run_for_player(player)
  if not (player and player.valid and player.surface) then
    return
  end

  local result = survey.resolve_request(player.force --[[@as LuaForce]], player.surface, player.position, player.selected)
  survey.print_result(player, result)
end

return survey
