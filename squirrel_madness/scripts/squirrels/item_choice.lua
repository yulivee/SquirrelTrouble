-- How desirable an item is for a squirrel, and which item it takes from a belt, chest, or feeder.

local constants = require("scripts.constants")
local target_ops = require("scripts.squirrels.target")

local CHEST_TYPES = {
  container = true,
  ["logistic-container"] = true
}

-- An item gets the bonus of each row that has a word in the item name.
local NAME_BONUSES = {
  {bonus = 60, words = {"science-pack"}},
  {bonus = 45, words = {"circuit", "module"}},
  {bonus = 25, words = {"steel", "iron", "copper"}},
  {bonus = 20, words = {"wood", "gear", "stick", "coal"}}
}

---@param text string
---@param words string[]
---@return boolean
local function contains_any(text, words)
  for _, word in ipairs(words) do
    if string.find(text, word, 1, true) then
      return true
    end
  end

  return false
end

---@param item_name string
---@return number
local function item_desirability(item_name)
  local prototype = prototypes.item[item_name]
  if not prototype then
    return 0
  end

  local lower_name = item_name:lower()
  local score = 5 ---@type number

  if item_name == constants.names.nut or item_name == "raw-fish" then
    score = score + 75
  end

  for _, row in ipairs(NAME_BONUSES) do
    if contains_any(lower_name, row.words) then
      score = score + row.bonus
    end
  end

  if prototype.fuel_value and prototype.fuel_value > 0 then
    score = score + 15
  end

  if prototype.subgroup and prototype.subgroup.name == "science-pack" then
    score = score + 30
  end

  score = score + math.min((prototype.stack_size or 1) / 20, 10)
  return score
end

-- A squirrel likes an item more when it is the preferred one, for example the one it stole last.
---@param item_name string
---@param preferred_item_name string?
---@return number
local function item_score(item_name, preferred_item_name)
  local score = item_desirability(item_name)
  if item_name == preferred_item_name then
    score = score + constants.squirrel_repeat_item_bonus
  end

  return score
end

---@param entity LuaEntity
---@param preferred_item_name string?
---@param allow_empty boolean?
---@param quality string?
---@return SquirrelTarget?
local function choose_belt_item(entity, preferred_item_name, allow_empty, quality)
  if not target_ops.BELT_TYPES[entity.type] then
    return nil
  end

  local best
  local best_score
  local max_line_index = math.min(entity.get_max_transport_line_index() --[[@as integer]], constants.squirrel_transport_line_scan_limit)

  for line_index = 1, max_line_index do
    local line = entity.get_transport_line(line_index --[[@as defines.transport_line]])

    if line and line.valid then
      for _, detail in ipairs(line.get_detailed_contents()) do
        if detail.stack and detail.stack.valid_for_read and (not quality or detail.stack.quality.name == quality) then
          local item_name = detail.stack.name
          local score = item_score(item_name, preferred_item_name)

          if not best or score > best_score then
            best = target_ops.serialize_target(entity, "belt", item_name, 1)
            best.line_index = line_index
            best_score = score
          end
        end
      end
    end
  end

  if not best and allow_empty then
    best = target_ops.serialize_target(entity, "belt", nil, 1)
    best.line_index = 1
  end

  return best
end

-- Feeders and forest stashes are containers too, but a squirrel eats from a feeder and keeps its loot
-- in a stash. It steals from neither.
---@param entity LuaEntity
---@return boolean?
local function is_theft_chest(entity)
  return CHEST_TYPES[entity.type]
    and not constants.feeder_variant_by_name[entity.name]
    and entity.name ~= constants.names.stash
end

---@param entity LuaEntity
---@param preferred_item_name string?
---@return SquirrelTarget?
local function choose_chest_item(entity, preferred_item_name)
  if not is_theft_chest(entity) then
    return nil
  end

  local inventory = entity.get_inventory(defines.inventory.chest)
  if not (inventory and inventory.valid and not inventory.is_empty()) then
    return nil
  end

  local best
  local best_score
  for _, item in ipairs(inventory.get_contents()) do
    local score = item_score(item.name, preferred_item_name)

    if not best or score > best_score then
      local prototype = prototypes.item[item.name]
      local stack_size = (prototype and prototype.stack_size) or 1
      best = target_ops.serialize_target(entity, "chest", item.name, math.min(item.count or 1, stack_size))
      best_score = score
    end
  end

  return best
end

---@param entity LuaEntity
---@return SquirrelTarget?
local function choose_feeder_item(entity)
  if not constants.feeder_variant_by_name[entity.name] then
    return nil
  end

  local inventory = entity.get_inventory(defines.inventory.chest)
  local nut_count = inventory and inventory.valid and inventory.get_item_count(constants.names.nut) or 0
  if nut_count <= 0 then
    return nil
  end

  return target_ops.serialize_target(entity, "feeder", constants.names.nut, 1)
end

-- The most desirable item that the squirrel can take from the entity, as a target, or nil.
-- With allow_empty_belt, an empty belt is a target without an item: a squirrel can still sit on it.
---@param entity LuaEntity
---@param target_type SquirrelTargetType
---@param preferred_item_name string?
---@param allow_empty_belt boolean?
---@return SquirrelTarget?
local function choose_item(entity, target_type, preferred_item_name, allow_empty_belt)
  if target_type == "belt" then
    return choose_belt_item(entity, preferred_item_name, allow_empty_belt)
  elseif target_type == "chest" then
    return choose_chest_item(entity, preferred_item_name)
  elseif target_type == "feeder" then
    return choose_feeder_item(entity)
  end

  return nil
end

return {
  item_desirability = item_desirability,
  choose_belt_item = choose_belt_item,
  choose_item = choose_item
}
