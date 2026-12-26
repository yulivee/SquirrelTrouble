local constants = require("scripts.constants")
local position_ops = require("scripts.squirrels.position")
local storage_ops = require("scripts.squirrels.storage")
local target_ops = require("scripts.squirrels.target")

---@class ForestStash
---@field stash_id integer
---@field entity LuaEntity can be invalid
---@field surface_index integer
---@field region_x integer
---@field region_y integer
---@field position MapPosition.struct

---@param record SquirrelRecord?
---@param stash_id integer?
local function set_record_stash(record, stash_id)
  if not record or record.stash_id == stash_id then
    return
  end

  local target_counts = storage_ops.get_stash_target_counts()
  if record.stash_id then
    local remaining = (target_counts[record.stash_id] or 0) - 1
    if remaining > 0 then
      target_counts[record.stash_id] = remaining
    else
      target_counts[record.stash_id] = nil
    end
  end

  record.stash_id = stash_id

  if stash_id then
    target_counts[stash_id] = (target_counts[stash_id] or 0) + 1
  end
end

---@param surface_index integer
---@param region_x integer
---@param region_y integer
---@return {stash_id: integer, entity: LuaEntity, region_x: integer, region_y: integer, position: MapPosition.struct}[]
local function available_region_stashes(surface_index, region_x, region_y)
  local matches = {}

  for stash_id in pairs(storage_ops.get_region_stash_entry(surface_index, region_x, region_y).ids) do
    local stash = storage_ops.get_surface_stashes(surface_index)[stash_id]
    if stash then
      local entity = target_ops.resolve_entity_reference(stash.entity)
      if entity and entity.valid then
        matches[#matches + 1] = {
          stash_id = stash_id,
          entity = entity,
          region_x = stash.region_x,
          region_y = stash.region_y,
          position = position_ops.clone(entity.position)
        }
      else
        storage_ops.get_surface_stashes(surface_index)[stash_id] = nil
        storage_ops.get_region_stash_entry(surface_index, region_x, region_y).ids[stash_id] = nil
      end
    end
  end

  table.sort(matches, function(left, right)
    return left.stash_id < right.stash_id
  end)

  return matches
end

---@param entity LuaEntity?
---@param region_x integer
---@param region_y integer
---@return integer?
local function register_stash(entity, region_x, region_y)
  if not (entity and entity.valid) then
    return nil
  end

  local stash_id = storage_ops.next_stash_id()
  storage_ops.get_surface_stashes(entity.surface.index)[stash_id] = {
    stash_id = stash_id,
    entity = entity,
    surface_index = entity.surface.index,
    region_x = region_x,
    region_y = region_y,
    position = position_ops.clone(entity.position)
  }
  storage_ops.get_region_stash_entry(entity.surface.index, region_x, region_y).ids[stash_id] = true
  return stash_id
end

-- Saves from before 2026-04-10 have stashes, but not the index by region.
local function index_all_stashes()
  for surface_index, stashes in pairs(storage.squirrel_stashes) do
    for stash_id, stash in pairs(stashes) do
      storage_ops.get_region_stash_entry(surface_index, stash.region_x, stash.region_y).ids[stash_id] = true
    end
  end
end

-- Counts from zero, because current saves have counts already. A record can keep the id of a stash that is gone.
local function recount_stash_targets()
  local target_counts = {}
  for _, record in pairs(storage_ops.get_squirrel_store()) do
    local stash = record.stash_id and storage_ops.get_surface_stashes(record.surface_index)[record.stash_id]
    if stash and target_ops.resolve_entity_reference(stash.entity) then
      target_counts[record.stash_id] = (target_counts[record.stash_id] or 0) + 1
    end
  end
  storage.squirrel_stash_target_counts = target_counts
end

---@param surface_index integer
---@param stash_id integer
local function unregister_stash(surface_index, stash_id)
  local stash = storage_ops.get_surface_stashes(surface_index)[stash_id]
  if not stash then
    return
  end

  storage_ops.get_surface_stashes(surface_index)[stash_id] = nil
  storage_ops.get_stash_target_counts()[stash_id] = nil

  local region_entry = storage_ops.get_region_stash_entry(surface_index, stash.region_x, stash.region_y)
  region_entry.ids[stash_id] = nil
  if not next(region_entry.ids) then
    storage_ops.get_surface_stashes_by_region(surface_index)[storage_ops.region_key(stash.region_x, stash.region_y)] = nil
  end
end

---@param entity LuaEntity
---@param item_stack SquirrelLoot?
---@return boolean?
local function stash_can_accept(entity, item_stack)
  local inventory = entity.get_inventory(defines.inventory.chest)
  local stack = item_stack or {name = constants.names.nut, count = 1}
  return inventory and inventory.valid and inventory.can_insert(stack)
end

---@param inventory LuaInventory?
---@return integer
local function inventory_total_count(inventory)
  if not (inventory and inventory.valid) then
    return 0
  end

  local total = 0
  for _, item in ipairs(inventory.get_contents()) do
    total = total + (item.count or 0)
  end

  return total
end

-- True when a tree trunk sits south of this spot close enough that its canopy would draw over a
-- stash placed here. can_place_entity only tests collision boxes, which tree sprites overhang by
-- several tiles, so a colliding-free spot can still be completely hidden.
---@param surface LuaSurface
---@param position MapPosition
---@return boolean
local function is_canopy_occluded(surface, position)
  return surface.count_entities_filtered({
    type = "tree",
    area = {
      left_top = {
        x = position.x - constants.squirrel_stash_occlusion_width,
        y = position.y --[[@as number]]
      },
      right_bottom = {
        x = position.x + constants.squirrel_stash_occlusion_width,
        y = position.y + constants.squirrel_stash_occlusion_reach
      }
    },
    limit = 1
  }) > 0
end

---@param surface LuaSurface
---@param origin MapPosition
---@return MapPosition?
local function find_stash_position(surface, origin)
  ---@param position MapPosition
  ---@return boolean
  local function placeable(position)
    return surface.can_place_entity({
      name = constants.names.stash,
      position = position,
      force = "neutral"
    })
  end

  local fallback = nil

  ---@param position MapPosition
  ---@return MapPosition?
  local function consider(position)
    if not placeable(position) then
      return nil
    end

    if not is_canopy_occluded(surface, position) then
      return position
    end

    fallback = fallback or position
    return nil
  end

  local visible_origin = consider(position_ops.clone(origin))
  if visible_origin then
    return visible_origin
  end

  for current_radius = 0.5, constants.squirrel_stash_search_radius, 0.5 do
    local samples = math.max(8, math.floor((current_radius * math.pi * 2) / 0.5))

    for sample = 1, samples do
      local angle = (sample / samples) * math.pi * 2
      local candidate = consider({
        x = origin.x + (math.cos(angle) * current_radius),
        y = origin.y + (math.sin(angle) * current_radius)
      })

      if candidate then
        return candidate
      end
    end
  end

  -- Deep forest can leave no unoccluded spot at all. A hidden stash still beats no stash, so fall
  -- back to the nearest merely-placeable position rather than losing the squirrel's hoard.
  return fallback or surface.find_non_colliding_position(
    constants.names.stash,
    origin,
    constants.squirrel_stash_search_radius,
    0.5,
    true
  )
end

---@param record SquirrelRecord
---@param item_stack SquirrelLoot?
---@param origin_position MapPosition?
---@return LuaEntity?
local function ensure_stash(record, item_stack, origin_position)
  local surface = game.surfaces[record.surface_index]
  if not surface then
    return nil
  end

  local preferred = record.stash_id and storage_ops.get_surface_stashes(record.surface_index)[record.stash_id] or nil
  local preferred_entity = preferred and target_ops.resolve_entity_reference(preferred.entity) or nil
  if preferred_entity and stash_can_accept(preferred_entity, item_stack) then
    return preferred_entity
  end

  for _, stash in ipairs(available_region_stashes(record.surface_index, record.region_x, record.region_y)) do
    if stash_can_accept(stash.entity, item_stack) then
      set_record_stash(record, stash.stash_id)
      return stash.entity
    end
  end

  local region_stashes = available_region_stashes(record.surface_index, record.region_x, record.region_y)
  local allow_overflow = item_stack ~= nil
  if #region_stashes >= constants.max_stashes_per_region and not allow_overflow then
    if region_stashes[1] then
      set_record_stash(record, region_stashes[1].stash_id)
      return region_stashes[1].entity
    end
    return nil
  end

  local position = find_stash_position(surface, origin_position or record.home_position)
  if not position then
    return nil
  end

  local created = surface.create_entity({
    name = constants.names.stash,
    position = position,
    force = "neutral",
    create_build_effect_smoke = false,
    spawn_decorations = false
  })

  if created and created.valid then
    set_record_stash(record, register_stash(created, record.region_x, record.region_y))
    return created
  end

  return nil
end

---@param surface_index integer?
---@return integer
local function cleanup_empty_stashes(surface_index)
  local destroyed = 0

  for current_surface_index, stashes in pairs(storage.squirrel_stashes or {}) do
    if not surface_index or current_surface_index == surface_index then
      for stash_id, stash in pairs(stashes) do
        local entity = target_ops.resolve_entity_reference(stash.entity)
        if not (entity and entity.valid) then
          unregister_stash(current_surface_index, stash_id)
        else
          local inventory = entity.get_inventory(defines.inventory.chest)
          if inventory and inventory.valid and inventory.is_empty() then
            if not storage_ops.get_stash_target_counts()[stash_id] then
              entity.destroy()
              unregister_stash(current_surface_index, stash_id)
              destroyed = destroyed + 1
            end
          end
        end
      end
    end
  end

  return destroyed
end

return {
  set_record_stash = set_record_stash,
  available_region_stashes = available_region_stashes,
  register_stash = register_stash,
  index_all_stashes = index_all_stashes,
  recount_stash_targets = recount_stash_targets,
  unregister_stash = unregister_stash,
  stash_can_accept = stash_can_accept,
  inventory_total_count = inventory_total_count,
  find_stash_position = find_stash_position,
  ensure_stash = ensure_stash,
  cleanup_empty_stashes = cleanup_empty_stashes
}
