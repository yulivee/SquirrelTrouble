local M = {}

---@param direction defines.direction
---@return number
function M.direction_to_orientation(direction)
  if direction == defines.direction.east then
    return 0.25
  end
  if direction == defines.direction.south then
    return 0.5
  end
  if direction == defines.direction.west then
    return 0.75
  end
  return 0
end

---@param record SquirrelRecord
function M.destroy_render(record)
  if record.render_id then
    record.render_id.destroy()
  end

  if record.render_count_id then
    record.render_count_id.destroy()
  end

  record.render_id = nil
  record.render_count_id = nil
end

-- The items that the player sees above the squirrel: its loot, or the item from its place on a belt.
---@param record SquirrelRecord
---@return CarriedItems?
function M.visible_items(record)
  return record.carrying or record.belt_ride and record.belt_ride.item or nil
end

---@param record SquirrelRecord
---@param entity LuaEntity?
function M.sync_render(record, entity)
  M.destroy_render(record)

  local items = M.visible_items(record)
  if not (items and items.name and entity and entity.valid) then
    return
  end

  local sprite = "item/" .. items.name
  local render_id = rendering.draw_sprite({
    sprite = sprite,
    target = {
      entity = entity,
      offset = {0, -0.9}
    },
    surface = entity.surface,
    x_scale = 0.55,
    y_scale = 0.55,
    render_layer = "higher-object-under"
  })

  if render_id then
    record.render_id = render_id
  else
    record.render_id = rendering.draw_sprite({
      sprite = "utility/questionmark",
      target = {
        entity = entity,
        offset = {0, -0.9}
      },
      surface = entity.surface,
      x_scale = 0.55,
      y_scale = 0.55,
      render_layer = "higher-object-under"
    })
  end

  record.render_count_id = rendering.draw_text({
    text = tostring(items.count or 0),
    target = {
      entity = entity,
      offset = {0.45, -0.95}
    },
    surface = entity.surface,
    color = {r = 1, g = 1, b = 1, a = 1},
    scale = 1.0,
    alignment = "center",
    vertical_alignment = "middle",
    use_rich_text = false
  })
end

return M
