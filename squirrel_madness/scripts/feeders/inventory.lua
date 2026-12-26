local constants = require("scripts.constants")

local M = {}

---@param name string
---@return boolean
function M.is_feeder_name(name)
  return constants.feeder_variant_by_name[name] ~= nil
end

---@param entity LuaEntity
---@return LuaInventory?
function M.get_inventory(entity)
  return entity.get_inventory(defines.inventory.chest)
end

---@param entity LuaEntity
---@return integer
function M.get_nut_count(entity)
  local inventory = M.get_inventory(entity)
  if not (inventory and inventory.valid) then
    return 0
  end

  return inventory.get_item_count(constants.names.nut)
end

---@param nut_count integer
---@return boolean
function M.is_stocked(nut_count)
  return nut_count >= constants.stocked_feeder_threshold
end

---@param nut_count integer
---@return boolean
function M.wants_full_variant(nut_count)
  return nut_count >= constants.feeder_visual_stock_threshold
end

return M
