local M = {}

---@alias Area {left_top: MapPosition.struct, right_bottom: MapPosition.struct}

---@overload fun(position: MapPosition): MapPosition.struct
---@param position MapPosition?
---@return MapPosition.struct?
function M.clone(position)
  if not position then
    return nil
  end

  return {
    x = position.x,
    y = position.y
  } --[[@as MapPosition.struct]]
end

return M
