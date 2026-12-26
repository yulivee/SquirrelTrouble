---@param entity LuaEntity?
---@param destination MapPosition
---@return boolean
local function move_entity(entity, destination)
  if not (entity and entity.valid) then
    return false
  end

  local commandable = entity.commandable
  if not commandable then
    error(("Expected squirrel entity '%s' to be commandable"):format(entity.name))
  end

  commandable.set_command({
    type = defines.command.go_to_location,
    destination = destination,
    radius = 0.8,
    distraction = defines.distraction.none
  })

  return true
end

---@param entity LuaEntity?
local function stop_entity(entity)
  if not (entity and entity.valid) then
    return
  end

  local commandable = entity.commandable
  if not commandable then
    error(("Expected squirrel entity '%s' to be commandable"):format(entity.name))
  end

  commandable.set_command({
    type = defines.command.stop,
    distraction = defines.distraction.none
  })
end

local M = {}

M.move_entity = move_entity
M.stop_entity = stop_entity

return M
