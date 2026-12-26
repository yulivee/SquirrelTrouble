-- How desirable an item is for a squirrel, and which item it takes from a belt, chest, or feeder.

local constants = require("scripts.constants")
local target_ops = require("scripts.squirrels.target")

local BELT_TYPES = target_ops.BELT_TYPES
local serialize_target = target_ops.serialize_target

local CHEST_TYPES = {
  container = true,
  ["logistic-container"] = true
}

local function item_desirability(item_name)
  local prototype = prototypes.item[item_name]
  if not prototype then
    return 0
  end

  local lower_name = item_name:lower()
  local score = 5

  if item_name == constants.names.nut or item_name == "raw-fish" then
    score = score + 75
  end

  if string.find(lower_name, "science%-pack") then
    score = score + 60
  end

  if string.find(lower_name, "circuit", 1, true) or string.find(lower_name, "module", 1, true) then
    score = score + 45
  end

  if
    string.find(lower_name, "steel", 1, true)
    or string.find(lower_name, "iron", 1, true)
    or string.find(lower_name, "copper", 1, true)
  then
    score = score + 25
  end

  if
    string.find(lower_name, "wood", 1, true)
    or string.find(lower_name, "gear", 1, true)
    or string.find(lower_name, "stick", 1, true)
    or string.find(lower_name, "coal", 1, true)
  then
    score = score + 20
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

local function choose_belt_item(entity, preferred_item_name, allow_empty, quality)
  if not BELT_TYPES[entity.type] then
    return nil
  end

  local best
  local max_line_index = math.min(entity.get_max_transport_line_index(), constants.squirrel_transport_line_scan_limit)

  for line_index = 1, max_line_index do
    local line = entity.get_transport_line(line_index)

    if line and line.valid then
      for _, detail in ipairs(line.get_detailed_contents()) do
        if detail.stack and detail.stack.valid_for_read and (not quality or detail.stack.quality.name == quality) then
          local item_name = detail.stack.name
          local score = item_desirability(item_name)
          if preferred_item_name and preferred_item_name == item_name then
            score = score + constants.squirrel_repeat_item_bonus
          end

          if not best or score > best.score then
            best = serialize_target(entity, "belt", item_name, 1)
            best.line_index = line_index
            best.score = score
          end
        end
      end
    end
  end

  if not best and allow_empty then
    best = serialize_target(entity, "belt", nil, 1)
    best.line_index = 1
    best.score = 4
  end

  return best
end

local function choose_chest_item(entity, preferred_item_name)
  if not CHEST_TYPES[entity.type] or entity.type == "infinity-container" then
    return nil
  end

  local inventory = entity.get_inventory(defines.inventory.chest)
  if not (inventory and inventory.valid and not inventory.is_empty()) then
    return nil
  end

  local best
  for _, item in ipairs(inventory.get_contents()) do
    local score = item_desirability(item.name)
    if preferred_item_name and preferred_item_name == item.name then
      score = score + constants.squirrel_repeat_item_bonus
    end

    if not best or score > best.score then
      local prototype = prototypes.item[item.name]
      local stack_size = (prototype and prototype.stack_size) or 1
      best = serialize_target(entity, "chest", item.name, math.min(item.count or 1, stack_size))
      best.score = score
    end
  end

  return best
end

local function choose_feeder_item(entity, report)
  if not constants.feeder_variant_by_name[entity.name] then
    return nil
  end

  local inventory = entity.get_inventory(defines.inventory.chest)
  local nut_count = inventory and inventory.valid and inventory.get_item_count(constants.names.nut) or 0
  if nut_count <= 0 then
    return nil
  end

  local target = serialize_target(entity, "feeder", constants.names.nut, 1)
  target.score = item_desirability(constants.names.nut)
    + constants.squirrel_feeder_target_bonus
    + math.min((report and report.habitat_pressure or 0) / 8, 10)
  return target
end

return {
  item_desirability = item_desirability,
  choose_belt_item = choose_belt_item,
  choose_chest_item = choose_chest_item,
  choose_feeder_item = choose_feeder_item
}
