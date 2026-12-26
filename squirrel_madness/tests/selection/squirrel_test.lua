-- Behavioral tests for scripts/selection/squirrel.lua: the panel that shows a
-- player the selected squirrel. The panel renders through the public squirrel
-- views, so its values must match the squirrel snapshot and the selection
-- overlay state. The last tests cover the overlays, which are a debug option.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local relocation = require("scripts.relocation")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3200, y = 3000}
local PANEL_NAME = "squirrel_madness_selected_squirrel_panel"
local spawned_entities ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

---@param origin MapPosition
---@param radius number
---@return Area
local function square_area(origin, radius)
  return {
    left_top = {x = origin.x - radius, y = origin.y - radius},
    right_bottom = {x = origin.x + radius, y = origin.y + radius}
  }
end

local function clear_origin()
  for _, entity in ipairs(surface().find_entities_filtered({area = square_area(ORIGIN, 48)})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

local function reset_storage()
  storage.regions = {}
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_region_activity = {}
end

local function spawn_squirrel_in_forest()
  for index = 1, 18 do
    spawned_entities[#spawned_entities + 1] = surface().create_entity({
      name = "tree-01",
      position = {
        x = ORIGIN.x + (((index - 1) % 6) * 4),
        y = ORIGIN.y + (math.floor((index - 1) / 6) * 4)
      }
    })
  end

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(entity)
  ---@cast entity -?
  return squirrel_id, entity
end

describe("selection squirrel panel and overlays", function()
  local relocation_researched

  before_each(function()
    relocation_researched = player().force.technologies[constants.technologies.wildlife_relocation].researched
    player().force.technologies[constants.technologies.wildlife_relocation].researched = false
    spawned_entities = {}
    reset_storage()
    selection.squirrel.reset()
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
    clear_origin()
  end)

  after_each(function()
    player().selected = nil
    selection.squirrel.reset()
    player().teleport({x = 0, y = 0}, surface())

    for _, entity in ipairs(spawned_entities) do
      if entity.valid then
        entity.destroy()
      end
    end

    clear_origin()
    reset_storage()
    player().force.technologies[constants.technologies.wildlife_relocation].researched = relocation_researched
  end)

  it("renders the selected squirrel's panel with the values of the public squirrel views", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    player().selected = entity
    assert.equal(entity, player().selected)

    selection.update_for_player(player(), game.tick)

    local snapshot = squirrels.snapshot(squirrel_id)
    local overlay = squirrels.selection_overlay_state(entity, game.tick)
    assert.is_not_nil(snapshot)
    assert.is_not_nil(overlay)

    local panel = selection.squirrel.state(player().index)
    assert.is_table(panel)
    assert.equal(entity.unit_number, panel.unit_number)
    assert.equal(snapshot.surface_index, panel.surface_index)
    assert.equal(snapshot.region_x, panel.region_x)
    assert.equal(snapshot.region_y, panel.region_y)
    assert.equal(overlay.region_x, panel.region_x)
    assert.equal(overlay.region_y, panel.region_y)
    assert.equal(overlay.state, panel.state)
    assert.equal(overlay.habitat_pressure, panel.habitat_pressure)
    assert.is_true(panel.relocation_locked)

    local frame = player().gui.left[PANEL_NAME] ---@type LuaGuiElement
    assert.is_not_nil(frame)
    local labels = frame.children[1].children
    local state_caption = labels[1].caption
    assert.equal("gui.squirrel-madness-squirrel-panel-state", state_caption[1])
    assert.equal("gui.squirrel-madness-squirrel-state-" .. overlay.state, state_caption[2][1])
    local home_caption = labels[2].caption
    assert.equal("gui.squirrel-madness-squirrel-panel-home", home_caption[1])
    assert.equal(tostring(snapshot.region_x), tostring(home_caption[2]))
    assert.equal(tostring(snapshot.region_y), tostring(home_caption[3]))
  end)

  -- Pressure rises while the squirrel stays selected.
  ---@param squirrel_id integer
  local function raise_pressure(squirrel_id)
    local home = squirrels.snapshot(squirrel_id).home_position
    regions.note_tree_loss(surface().index, home, 8, game.tick)
  end

  it("updates the panel while the squirrel stays selected", function()
    local squirrel_id, entity = spawn_squirrel_in_forest()
    -- Squirrels without a player near them are removed.
    player().teleport({x = ORIGIN.x + 6, y = ORIGIN.y - 6}, surface())
    player().selected = entity
    selection.update_for_player(player(), game.tick)
    local before = selection.squirrel.state(player().index).habitat_pressure

    raise_pressure(squirrel_id)

    async(constants.survey_overlay_refresh_interval * 3)
    after_ticks(constants.survey_overlay_refresh_interval + 1, function()
      local panel = selection.squirrel.state(player().index)
      assert.is_table(panel)
      assert.is_true(panel.habitat_pressure > before)

      local labels = player().gui.left[PANEL_NAME].children[1].children ---@type LuaGuiElement[]
      assert.equal(tostring(panel.habitat_pressure), tostring(labels[3].caption[2]))
      done()
    end)
  end)

  it("searches a relocation destination only for a new selection", function()
    player().force.technologies[constants.technologies.wildlife_relocation].researched = true
    local _, entity = spawn_squirrel_in_forest()
    local searches = 0
    local find_destination = relocation.find_destination
    ---@param surface_to_search LuaSurface
    ---@param origin_position MapPosition
    ---@param tick integer?
    ---@return RelocationCandidate?
    ---@return RelocationCandidate[]
    relocation.find_destination = function(surface_to_search, origin_position, tick)
      searches = searches + 1
      return find_destination(surface_to_search, origin_position, tick)
    end

    player().selected = entity
    selection.squirrel.show(player(), entity, game.tick)
    selection.squirrel.refresh_all(game.tick)
    selection.squirrel.refresh_all(game.tick)
    local while_selected = searches
    selection.squirrel.clear(player().index)
    selection.squirrel.show(player(), entity, game.tick)
    relocation.find_destination = find_destination

    assert.equal(1, while_selected)
    assert.equal(2, searches)
  end)

  it("tells the player whether a relocation is possible and why not", function()
    local _, entity = spawn_squirrel_in_forest()
    local find_destination = relocation.find_destination

    ---@param key string
    ---@return LocalisedString?
    local function shows(key)
      selection.squirrel.clear(player().index)
      selection.squirrel.show(player(), entity, game.tick)
      for _, label in ipairs(player().gui.left[PANEL_NAME].children[1].children) do
        if label.caption[1] == "gui.squirrel-madness-squirrel-panel-relocation-" .. key then
          return label.caption
        end
      end
      return nil
    end

    local locked = shows("locked")

    player().force.technologies[constants.technologies.wildlife_relocation].researched = true
    relocation.find_destination = function()
      return nil, {}
    end
    local none = shows("none")

    local destination = {
      region_x = 4,
      region_y = 7,
      forest_health = 80,
      squirrel_trust = 70,
      habitat_pressure = 10,
      tree_mass = 40
    }
    relocation.find_destination = function()
      return destination, {destination}
    end
    local ready = shows("ready")
    local outlook = shows("destination")
    relocation.find_destination = find_destination

    assert.is_not_nil(locked)
    assert.is_not_nil(none)
    assert.is_not_nil(ready)
    assert.equal("4", tostring(ready[2]))
    assert.equal("7", tostring(ready[3]))
    assert.is_not_nil(outlook)
    assert.equal("80", tostring(outlook[2]))
  end)

  it("shows and clears squirrel local and belt-interest overlays for the selecting player", function()
    local squirrel_id = spawn_squirrel_in_forest()
    local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local original = constants.debug_squirrel_selection_overlay

    assert.is_number(squirrel_id)
    assert.is_table(snapshot)

    constants.debug_squirrel_selection_overlay = true

    local shown = remote.call(
      constants.mod_name,
      "debug_show_squirrel_overlay",
      player().index,
      surface().index,
      snapshot.position.x,
      snapshot.position.y
    )
    local overlay = remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index)

    assert.is_table(shown)
    assert.is_table(overlay)
    assert.equal(shown.local_radius, overlay.local_radius)
    assert.equal(shown.belt_interest_radius, overlay.belt_interest_radius)
    assert.is_true(overlay.belt_interest_radius > overlay.local_radius)
    assert.equal(shown.state, overlay.state)
    assert.equal(2, overlay.render_count)

    assert.is_true(remote.call(constants.mod_name, "debug_clear_squirrel_overlay", player().index))
    assert.is_nil(remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index))

    constants.debug_squirrel_selection_overlay = original
  end)

  it("suppresses squirrel selection overlays when the debug flag is disabled", function()
    local squirrel_id = spawn_squirrel_in_forest()
    local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local original = constants.debug_squirrel_selection_overlay

    assert.is_number(squirrel_id)
    assert.is_table(snapshot)

    constants.debug_squirrel_selection_overlay = false

    local shown = remote.call(
      constants.mod_name,
      "debug_show_squirrel_overlay",
      player().index,
      surface().index,
      snapshot.position.x,
      snapshot.position.y
    )
    local overlay = remote.call(constants.mod_name, "debug_get_squirrel_overlay_state", player().index)

    constants.debug_squirrel_selection_overlay = original

    assert.is_nil(shown)
    assert.is_nil(overlay)
  end)
end)
