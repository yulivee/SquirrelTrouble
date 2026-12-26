-- The places where the mod keeps the world active for a player: around the
-- engineer and, in remote view, also around the map view. In remote view,
-- LuaPlayer.position and .surface are those of the map view, and only
-- physical_position and physical_surface tell where the engineer stands.

local M = {}

---@class ActivePlace
---@field key integer|string
---@field surface LuaSurface
---@field position MapPosition

-- Returns every active place of the connected players. The key of a place is
-- stable for the player, so callers can store what they last saw there.
---@return ActivePlace[]
function M.active()
  local places = {}

  for _, player in ipairs(game.connected_players) do
    places[#places + 1] = {
      key = player.index,
      surface = player.physical_surface,
      position = player.physical_position
    }

    if player.controller_type == defines.controllers.remote then
      places[#places + 1] = {
        key = player.index .. ":view",
        surface = player.surface,
        position = player.position
      }
    end
  end

  return places
end

return M
