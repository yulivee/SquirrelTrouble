local constants = require("scripts.constants")
local lifecycle = require("scripts.selection.lifecycle")
local relocation = require("scripts.relocation")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")
local technologies = require("scripts.util.technologies")

local LOCK_REFRESH_INTERVAL_TICKS = 10
local LOCK_CLEAR_GRACE_TICKS = 20

-- While a lock is there, the squirrel stays selected although the cursor has left it.
---@class SquirrelSelectionLock
---@field squirrel_id integer?
---@field squirrel_unit_number integer?
---@field surface_index integer
---@field expires_tick integer
---@field next_refresh_tick integer
---@field clear_candidate_tick integer?
---@field skip_extend_until_tick integer?

---@class FoundRelocation
---@field destination RelocationCandidate?
---@field candidate_count integer

---@class SquirrelSelectionContent : SelectionContent
---@field found FoundRelocation?

-- The values that the panel shows.
---@class SquirrelPanelState
---@field region_x integer
---@field region_y integer
---@field state SquirrelState
---@field habitat_pressure number
---@field habitat_pressure_band string
---@field relocation_available boolean
---@field relocation_locked boolean
---@field relocation_region_x integer?
---@field relocation_region_y integer?
---@field relocation_forest_health number?
---@field relocation_squirrel_trust number?
---@field relocation_habitat_pressure number?
---@field relocation_tree_mass number?
---@field relocation_candidate_count integer
---@field local_radius number?
---@field belt_interest_radius number?

---@class SquirrelSelectionState : SelectionState, SquirrelPanelState

---@return table<integer, SquirrelSelectionLock>
local function get_locks()
  storage.squirrel_selection_locks = storage.squirrel_selection_locks or {}
  return storage.squirrel_selection_locks
end

---@param state SquirrelState?
---@return LocalisedString
local function localized_squirrel_state(state)
  return {"gui.squirrel-madness-squirrel-state-" .. (state or "unknown")}
end

---@param player LuaPlayer
---@param squirrel LuaEntity
---@param tick integer?
---@return FoundRelocation?
local function find_relocation(player, squirrel, tick)
  if not technologies.force_has_technology(player.force --[[@as LuaForce]], constants.technologies.wildlife_relocation) then
    return nil
  end

  local destination, candidates = relocation.find_destination(squirrel.surface, squirrel.position, tick or game.tick)
  return {destination = destination, candidate_count = #candidates}
end

---@param squirrel LuaEntity
---@param view_state SquirrelOverlayState
---@param found FoundRelocation?
---@param tick integer?
---@return SelectionPanel
---@return SquirrelPanelState
local function describe_panel(squirrel, view_state, found, tick)
  local report = regions.get_region_report_by_coord(
    squirrel.surface,
    view_state.region_x,
    view_state.region_y,
    {fresh = true, tick = tick}
  )
  ---@type LocalisedString[]
  local labels = {
    {"gui.squirrel-madness-squirrel-panel-state", localized_squirrel_state(view_state.state)},
    {"gui.squirrel-madness-squirrel-panel-home", view_state.region_x, view_state.region_y},
    {
      "gui.squirrel-madness-squirrel-panel-pressure",
      report.habitat_pressure,
      {"message.squirrel-madness-band-" .. report.habitat_pressure_band}
    }
  }
  local destination = found and found.destination

  if not found then
    labels[#labels + 1] = {"gui.squirrel-madness-squirrel-panel-relocation-locked"}
  elseif not destination then
    labels[#labels + 1] = {"gui.squirrel-madness-squirrel-panel-relocation-none"}
  else
    labels[#labels + 1] = {"gui.squirrel-madness-squirrel-panel-relocation-ready", destination.region_x, destination.region_y}
    labels[#labels + 1] = {
      "gui.squirrel-madness-squirrel-panel-relocation-destination",
      destination.forest_health,
      destination.squirrel_trust,
      destination.habitat_pressure,
      destination.tree_mass
    }
    labels[#labels + 1] = {"gui.squirrel-madness-squirrel-panel-relocation-candidates", found.candidate_count}
  end

  return {
    caption = {"entity-name.squirrel"},
    width = 300,
    labels = labels
  }, {
    region_x = view_state.region_x,
    region_y = view_state.region_y,
    state = view_state.state,
    habitat_pressure = report.habitat_pressure,
    habitat_pressure_band = report.habitat_pressure_band,
    relocation_available = destination ~= nil,
    relocation_locked = found == nil,
    relocation_region_x = destination and destination.region_x or nil,
    relocation_region_y = destination and destination.region_y or nil,
    relocation_forest_health = destination and destination.forest_health or nil,
    relocation_squirrel_trust = destination and destination.squirrel_trust or nil,
    relocation_habitat_pressure = destination and destination.habitat_pressure or nil,
    relocation_tree_mass = destination and destination.tree_mass or nil,
    relocation_candidate_count = found and found.candidate_count or 0
  }
end

---@param squirrel LuaEntity
---@param view_state SquirrelOverlayState
---@return SelectionShape[]
local function debug_shapes(squirrel, view_state)
  if not constants.debug_squirrel_selection_overlay then
    return {}
  end

  return {
    {
      method = "draw_circle",
      params = {
        color = {r = 0.95, g = 0.49, b = 0.12, a = 0.11},
        radius = view_state.local_radius,
        filled = true,
        target = squirrel
      }
    },
    {
      method = "draw_circle",
      params = {
        color = {r = 0.95, g = 0.18, b = 0.12, a = 0.95},
        radius = view_state.belt_interest_radius,
        width = 2,
        filled = false,
        target = squirrel
      }
    }
  }
end

---@class SquirrelSelection : SelectionView
---@field state fun(player_index: integer): SquirrelSelectionState?
---@field show fun(player: LuaPlayer, entity: LuaEntity, tick: integer): SquirrelSelectionState?
local squirrel_selection = lifecycle.new({
  storage_key = "squirrel_selection_overlays",
  panel_name = "squirrel_madness_selected_squirrel_panel",
  matches = squirrels.is_squirrel_entity,
  ---@param player LuaPlayer
  ---@param squirrel LuaEntity
  ---@param tick integer
  ---@param previous SquirrelSelectionContent?
  ---@return SquirrelSelectionContent?
  describe = function(player, squirrel, tick, previous)
    local view_state = squirrels.selection_overlay_state(squirrel, tick)
    if not view_state then
      return nil
    end

    -- The search reads up to 168 regions, so do it only for a new selection.
    local found = previous and previous.found or find_relocation(player, squirrel, tick)
    local panel, state = describe_panel(squirrel, view_state, found, tick)
    state.local_radius = view_state.local_radius
    state.belt_interest_radius = view_state.belt_interest_radius

    return {shapes = debug_shapes(squirrel, view_state), panel = panel, state = state, found = found}
  end
}) --[[@as SquirrelSelection]]

-- What the player has opened, but only if it is an entity. For an open armor item, player.opened is an
-- equipment grid, and reading its name or unit_number is an error.
---@param player LuaPlayer
---@return LuaEntity?
local function opened_entity(player)
  local opened = player.opened
  if opened and opened.object_name == "LuaEntity" then
    return opened
  end

  return nil
end

---@param player_index integer
function squirrel_selection.clear_lock(player_index)
  get_locks()[player_index] = nil
end

function squirrel_selection.reset()
  squirrel_selection.clear_all()
  storage.squirrel_selection_locks = {}
end

---@param player LuaPlayer?
function squirrel_selection.clear_player(player)
  if not (player and player.valid) then
    return
  end

  squirrel_selection.clear_lock(player.index)
  squirrel_selection.clear(player.index)

  if squirrels.is_squirrel_entity(opened_entity(player)) then
    player.opened = nil
  end

  if squirrels.is_squirrel_entity(player.selected) then
    player.selected = nil
  end
end

---@param player LuaPlayer?
---@param tick integer
---@param from_lock_refresh boolean?
---@return LuaEntity?
function squirrel_selection.refresh(player, tick, from_lock_refresh)
  if not (player and player.valid) then
    return nil
  end

  local selected = player.selected
  local squirrel = squirrel_selection.current(player)

  if squirrel then
    local lock = get_locks()[player.index]
    local squirrel_id = squirrels.squirrel_id_for_entity(squirrel)
    local expires_tick = tick + constants.squirrel_selection_hold_ticks

    if
      lock
      and (
        from_lock_refresh
        or (lock.skip_extend_until_tick and tick <= lock.skip_extend_until_tick)
      )
      and lock.squirrel_id == squirrel_id
      and lock.squirrel_unit_number == squirrel.unit_number
      and lock.surface_index == squirrel.surface.index
    then
      lock.clear_candidate_tick = nil
      return squirrel
    end

    local next_refresh_tick = lock and lock.next_refresh_tick or tick
    get_locks()[player.index] = {
      squirrel_id = squirrel_id,
      squirrel_unit_number = squirrel.unit_number,
      surface_index = squirrel.surface.index,
      expires_tick = expires_tick,
      next_refresh_tick = next_refresh_tick,
      clear_candidate_tick = nil
    }
    return squirrel
  end

  local lock = get_locks()[player.index]
  if lock and (not selected or not selected.valid) and not squirrels.is_squirrel_entity(opened_entity(player)) then
    lock.clear_candidate_tick = lock.clear_candidate_tick or tick
    if tick >= (lock.clear_candidate_tick + LOCK_CLEAR_GRACE_TICKS) then
      squirrel_selection.clear_lock(player.index)
    end
    return nil
  end

  if lock and selected and selected.valid then
    lock.clear_candidate_tick = nil
  end

  if selected and selected.valid then
    local opened = opened_entity(player)
    if
      lock
      and opened
      and opened.valid
      and opened.unit_number
      and selected.unit_number
      and opened.unit_number == selected.unit_number
    then
      squirrel_selection.clear_lock(player.index)
      return nil
    end
  end

  if not lock or tick > lock.expires_tick then
    squirrel_selection.clear_lock(player.index)
    return nil
  end

  local locked = squirrels.entity_for_squirrel_id(lock.squirrel_id)
  if not (locked and locked.valid and squirrels.is_squirrel_entity(locked)) then
    squirrel_selection.clear_lock(player.index)
    return nil
  end

  local locked_surface = locked.surface
  if not (locked_surface and locked_surface.index == lock.surface_index) then
    squirrel_selection.clear_lock(player.index)
    return nil
  end

  if selected and selected.valid and selected.unit_number == locked.unit_number then
    return selected
  end

  lock.skip_extend_until_tick = tick + 1
  player.update_selected_entity(locked.position)

  local refreshed = squirrel_selection.current(player)
  if not (refreshed and refreshed.valid and refreshed.unit_number == locked.unit_number) then
    return nil
  end

  return refreshed
end

---@param tick integer
function squirrel_selection.refresh_locked(tick)
  for player_index, lock in pairs(get_locks()) do
    local player = game.get_player(player_index)
    if player and player.valid and lock then
      local selected = squirrel_selection.current(player)
      local is_selected = selected
        and selected.unit_number == lock.squirrel_unit_number
        and selected.surface.index == lock.surface_index
      -- Keep lock stable while directly selected, but do not force reselection every tick.
      if not is_selected and tick >= (lock.next_refresh_tick or 0) then
        squirrel_selection.refresh(player, tick, true)
        local refreshed_lock = get_locks()[player_index]
        if refreshed_lock then
          refreshed_lock.next_refresh_tick = tick + LOCK_REFRESH_INTERVAL_TICKS
        end
      end
    end
  end
end

---@param player_index integer
---@return SquirrelSelectionLock?
function squirrel_selection.lock_state(player_index)
  return get_locks()[player_index]
end

return squirrel_selection
