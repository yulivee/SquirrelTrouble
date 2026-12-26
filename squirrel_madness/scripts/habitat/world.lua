local constants = require("scripts.constants")

local M = {}

---@param position MapPosition
---@return MapPosition.struct
function M.clone_position(position)
  return {x = position.x, y = position.y} --[[@as MapPosition.struct]]
end

---@param left MapPosition
---@param right MapPosition
---@return boolean
function M.positions_equal(left, right)
  return left.x == right.x and left.y == right.y
end

---@param chunk_position ChunkPosition
---@return string
function M.chunk_key(chunk_position)
  return chunk_position.x .. "," .. chunk_position.y
end

---@param chunk_position ChunkPosition
---@return Area
function M.chunk_area(chunk_position)
  local left = chunk_position.x * constants.chunk_size
  local top = chunk_position.y * constants.chunk_size

  return {
    left_top = {x = left, y = top},
    right_bottom = {
      x = left + constants.chunk_size,
      y = top + constants.chunk_size
    }
  }
end

---@param surface LuaSurface?
---@return boolean?
---@return_cast surface LuaSurface
function M.is_supported_surface(surface)
  return surface and surface.valid and surface.name == constants.primary_surface_name
end

---@param surface LuaSurface
---@param name string
---@param position MapPosition
---@param raise_built boolean
---@return LuaEntity?
function M.create_neutral_entity(surface, name, position, raise_built)
  return surface.create_entity({
    name = name,
    position = position,
    force = "neutral",
    raise_built = raise_built,
    create_build_effect_smoke = false,
    spawn_decorations = false
  })
end

---@param surface LuaSurface
---@param name string
---@param position MapPosition
---@return LuaEntity?
function M.find_named_entity(surface, name, position)
  local matches = surface.find_entities_filtered({
    position = position,
    name = name,
    limit = 1
  })

  return matches[1]
end

return M
