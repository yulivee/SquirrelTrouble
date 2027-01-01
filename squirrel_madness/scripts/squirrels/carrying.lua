local constants = require("scripts.constants")
local render_ops = require("scripts.squirrels.render")
local stash_ops = require("scripts.squirrels.stash")

-- The items that a squirrel carries: its loot, or the item from its place on a belt.
---@class CarriedItems : ItemStackDefinition
---@field name string
---@field count integer
---@field quality string? nil in a save of an older version, where the items are normal

---@param record SquirrelRecord
---@param entity LuaEntity?
local function clear_carrying(record, entity)
  record.carrying = nil
  render_ops.sync_render(record, entity)
end

---@param item_name string
---@return integer
local function carrying_stack_size(item_name)
  local prototype = prototypes.item[item_name]
  return (prototype and prototype.stack_size) or 1
end

---@param record SquirrelRecord
---@param item_name string
---@return integer
local function carrying_count(record, item_name)
  if record.carrying and record.carrying.name == item_name then
    return record.carrying.count or 0
  end

  return 0
end

---@param record SquirrelRecord
---@param item_name string
---@return integer
local function carrying_remaining_capacity(record, item_name)
  return math.max(0, carrying_stack_size(item_name) - carrying_count(record, item_name))
end

-- Puts the loot into the stash. Returns false when no stash can take all of
-- it. The squirrel then keeps the rest.
---@param record SquirrelRecord
---@param entity LuaEntity
---@return boolean
local function deposit(record, entity)
  if not record.carrying then
    return true
  end

  local stash = stash_ops.ensure_stash(record, record.carrying, entity.position)
  local surface = game.surfaces[record.surface_index]
  if not surface then
    return false
  end

  if stash and stash.valid then
    local inventory = stash.get_inventory(defines.inventory.chest)
    if inventory and inventory.valid then
      record.carrying.count = record.carrying.count - inventory.insert(record.carrying)
      if record.carrying.count == 0 then
        clear_carrying(record, entity)
        return true
      end
      render_ops.sync_render(record, entity)
    end
  end

  return false
end

-- Drops the items on the ground. They are lost only when the ground there was deleted and no other ground is near.
---@param surface LuaSurface
---@param position MapPosition
---@param items CarriedItems
local function drop_items(surface, position, items)
  -- When the ground at the position was deleted, the game searches all other chunks, and forever if there are none.
  -- So the items go to the nearest ground within one region, or are lost.
  local has_ground = surface.is_chunk_generated({
    math.floor(position.x / constants.chunk_size),
    math.floor(position.y / constants.chunk_size)
  })
  surface.spill_item_stack({
    position = position,
    stack = items,
    enable_looted = true,
    force = nil,
    allow_belts = false,
    max_radius = not has_ground and constants.region_tile_span or nil,
    use_start_position_on_failure = has_ground
  })
end

-- Drops the loot on the ground. Call it when a squirrel leaves the place where it carries the loot, so that stolen
-- items are not lost.
---@param record SquirrelRecord
---@param surface LuaSurface
---@param position MapPosition
local function spill(record, surface, position)
  if record.carrying then
    drop_items(surface, position, record.carrying)
    clear_carrying(record, nil)
  end
end

---@param record SquirrelRecord
---@param entity LuaEntity
local function deposit_or_spill(record, entity)
  if not deposit(record, entity) then
    spill(record, entity.surface, entity.position)
  end
end

-- Everything that is needed to give the items back as they were.
---@param stack LuaItemStack
---@return CarriedItems
local function copy_items(stack)
  return {
    name = stack.name,
    count = stack.count,
    quality = stack.quality.name,
    health = stack.health < 1 and stack.health or nil,
    ammo = stack.is_ammo and stack.ammo or nil,
    durability = stack.is_tool and stack.durability or nil,
    spoil_percent = stack.spoil_percent > 0 and stack.spoil_percent or nil
  }
end

-- A squirrel carries one quality at a time, so more of the same item must
-- have the quality of the loot.
---@param record SquirrelRecord
---@param entity LuaEntity?
---@param item_name string
---@param count integer
---@param quality string?
local function set_carrying(record, entity, item_name, count, quality)
  local total = count

  if record.carrying and record.carrying.name == item_name then
    total = record.carrying.count + count
  end

  record.carrying = {name = item_name, count = total, quality = quality}
  record.last_loot_name = item_name
  render_ops.sync_render(record, entity)
end

return {
  carrying_stack_size = carrying_stack_size,
  carrying_count = carrying_count,
  carrying_remaining_capacity = carrying_remaining_capacity,
  deposit = deposit,
  spill = spill,
  deposit_or_spill = deposit_or_spill,
  copy_items = copy_items,
  drop_items = drop_items,
  set_carrying = set_carrying
}
