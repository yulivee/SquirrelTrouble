local feeders = require("scripts.feeders.module")
local lifecycle = require("scripts.selection.lifecycle")

---@class FeederSelectionState : SelectionState
---@field stocked boolean
---@field radius number

---@class FeederSelection : SelectionView
---@field state fun(player_index: integer): FeederSelectionState?
---@field show fun(player: LuaPlayer, entity: LuaEntity, tick: integer): FeederSelectionState?

return lifecycle.new({
  storage_key = "feeder_selection_overlays",
  matches = feeders.is_feeder_entity,
  ---@param _ LuaPlayer
  ---@param feeder LuaEntity
  ---@return SelectionContent?
  describe = function(_, feeder)
    local feeder_state = feeders.debug_state(feeder.surface.index, feeder.position)
    if not feeder_state then
      return nil
    end

    local stocked = feeder_state.stocked
    local fill_color = stocked
        and {r = 0.34, g = 0.74, b = 0.22, a = 0.11}
      or {r = 0.72, g = 0.44, b = 0.16, a = 0.09}
    local outline_color = stocked
        and {r = 0.64, g = 0.92, b = 0.28, a = 0.95}
      or {r = 0.92, g = 0.62, b = 0.24, a = 0.95}
    local radius = feeders.protection_radius(feeder.name)

    return {
      shapes = {
        {method = "draw_circle", params = {color = fill_color, radius = radius, filled = true, target = feeder}},
        {method = "draw_circle", params = {color = outline_color, radius = radius, width = 2, filled = false, target = feeder}}
      },
      state = {stocked = stocked, radius = radius}
    }
  end
}) --[[@as FeederSelection]]
