-- What a player sees while an entity is selected: shapes on the ground and, for
-- some kinds, a panel at the left. This module draws, updates and removes both.
-- A kind (survey station, feeder, squirrel) only says what to show.
--
-- A kind is a table with:
--   storage_key   key in `storage` for what each player sees now
--   panel_name    name of the GUI frame; nil for a kind without a panel
--   matches(entity)
--   describe(player, entity, tick, previous)
--     returns nil to show nothing, or a table with:
--       shapes  list of {method = "draw_circle", params = {...}}
--       panel   {caption, width, labels}
--       state   values that tests and debug tools read
--       and any other values that the kind needs again as `previous`
--     `previous` is the last result (without shapes) while the same entity
--     stays selected, and nil for a new selection.

local lifecycle = {}

---@class SelectionShape
---@field method "draw_circle"|"draw_rectangle"
---@field params table the parameters of the method in LuaRendering

---@class SelectionPanel
---@field caption LocalisedString
---@field width integer
---@field labels LocalisedString[]

---@class SelectionContent
---@field shapes SelectionShape[]? always there in the result of describe
---@field panel SelectionPanel?
---@field state table<string, any>

---@class SelectionKind
---@field storage_key string
---@field panel_name string?
---@field matches fun(entity: LuaEntity): boolean?
---@field describe fun(player: LuaPlayer, entity: LuaEntity, tick: integer, previous: SelectionContent?): SelectionContent?

---@class SelectionRecord
---@field unit_number integer?
---@field surface_index integer
---@field render_ids integer[]
---@field content SelectionContent

-- What every kind has in its state. Each kind adds its own values.
---@class SelectionState
---@field unit_number integer?
---@field surface_index integer
---@field render_ids integer[]
---@field render_count integer

---@param kind SelectionKind
---@return SelectionView
function lifecycle.new(kind)
  ---@class SelectionView
  local view = {}

  ---@return table<integer, SelectionRecord>
  local function get_shown()
    storage[kind.storage_key] = storage[kind.storage_key] or {}
    return storage[kind.storage_key]
  end

  ---@param record SelectionRecord
  local function destroy_shapes(record)
    for _, render_id in ipairs(record.render_ids or {}) do
      local render_object = rendering.get_object_by_id(render_id)
      if render_object and render_object.valid then
        render_object.destroy()
      end
    end
  end

  ---@param player LuaPlayer
  ---@param entity LuaEntity
  ---@param shapes SelectionShape[]
  ---@return integer[]
  local function draw_shapes(player, entity, shapes)
    local render_ids = {}

    for _, shape in ipairs(shapes) do
      shape.params.surface = entity.surface
      shape.params.players = {player.index}
      shape.params.draw_on_ground = true
      render_ids[#render_ids + 1] = rendering[shape.method](shape.params).id
    end

    return render_ids
  end

  ---@param player LuaPlayer
  ---@return LuaGuiElement?
  local function find_frame(player)
    local frame = kind.panel_name and player.gui.left[kind.panel_name]
    return frame and frame.valid and frame or nil
  end

  ---@param player LuaPlayer
  ---@param panel SelectionPanel
  local function draw_panel(player, panel)
    local frame = find_frame(player)
    if frame then
      frame.clear()
    else
      frame = player.gui.left.add({
        type = "frame",
        name = kind.panel_name,
        direction = "vertical",
        caption = panel.caption
      })
      frame.style.minimal_width = panel.width
    end

    local content = frame.add({type = "flow", direction = "vertical"})
    content.style.vertical_spacing = 2
    for _, caption in ipairs(panel.labels) do
      content.add({type = "label", caption = caption})
    end
  end

  ---@param player LuaPlayer?
  ---@return LuaEntity?
  function view.current(player)
    local selected = player and player.valid and player.selected or nil
    return selected and selected.valid and kind.matches(selected) and selected or nil
  end

  ---@param player_index integer
  ---@return boolean
  function view.clear(player_index)
    local shown = get_shown()
    local record = shown[player_index]
    if record then
      destroy_shapes(record)
      shown[player_index] = nil
    end

    local player = game.get_player(player_index)
    local frame = player and player.valid and find_frame(player)
    if frame then
      frame.destroy()
    end

    return record ~= nil
  end

  ---@param player LuaPlayer
  ---@param entity LuaEntity
  ---@param tick integer
  ---@return SelectionState?
  function view.show(player, entity, tick)
    local record = get_shown()[player.index]
    local same_entity = record
      and record.unit_number == entity.unit_number
      and record.surface_index == entity.surface.index
    local content = kind.describe(player, entity, tick, same_entity and record.content or nil)

    if not content then
      view.clear(player.index)
      return nil
    end

    if record then
      destroy_shapes(record)
    end
    ---@cast content.shapes -?
    local render_ids = draw_shapes(player, entity, content.shapes)
    content.shapes = nil
    if content.panel then
      draw_panel(player, content.panel)
    end

    get_shown()[player.index] = {
      unit_number = entity.unit_number,
      surface_index = entity.surface.index,
      render_ids = render_ids,
      content = content
    }

    return view.state(player.index)
  end

  ---@param tick integer
  function view.refresh_all(tick)
    local player_indices = {}
    for player_index in pairs(get_shown()) do
      player_indices[#player_indices + 1] = player_index
    end

    for _, player_index in ipairs(player_indices) do
      local player = game.get_player(player_index)
      local entity = view.current(player)
      if entity then
        view.show(player --[[@as LuaPlayer]], entity, tick)
      else
        view.clear(player_index)
      end
    end
  end

  -- Call this before the entity goes away.
  ---@param entity LuaEntity
  function view.clear_entity(entity)
    local player_indices = {}
    for player_index, record in pairs(get_shown()) do
      if record.unit_number == entity.unit_number and record.surface_index == entity.surface.index then
        player_indices[#player_indices + 1] = player_index
      end
    end

    for _, player_index in ipairs(player_indices) do
      view.clear(player_index)
    end
  end

  function view.clear_all()
    for _, player in pairs(game.players) do
      view.clear(player.index)
    end
    storage[kind.storage_key] = {}
  end

  -- What the player sees now, or nil.
  ---@param player_index integer
  ---@return SelectionState?
  function view.state(player_index)
    local record = get_shown()[player_index]
    if not record then
      return nil
    end

    local state = {
      unit_number = record.unit_number,
      surface_index = record.surface_index,
      render_ids = record.render_ids,
      render_count = #record.render_ids
    }
    for key, value in pairs(record.content.state) do
      state[key] = value
    end
    return state
  end

  return view
end

return lifecycle
