-- Behavioral tests for scripts/selection/squirrel.lua: the panel that shows a
-- player the selected squirrel. The panel renders through the public squirrel
-- views, so its values must match the squirrel snapshot and the selection
-- overlay state.

local constants = require("scripts.constants")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3200, y = 3000}
local PANEL_NAME = "squirrel_madness_selected_squirrel_panel"
local spawned_entities

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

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

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y)
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(entity)
  return squirrel_id, entity
end

describe("selection squirrel panel", function()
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

    local panel = selection.squirrel.panel_state(player().index)
    assert.is_table(panel)
    assert.equal(entity.unit_number, panel.squirrel_unit_number)
    assert.equal(snapshot.surface_index, panel.surface_index)
    assert.equal(snapshot.region_x, panel.region_x)
    assert.equal(snapshot.region_y, panel.region_y)
    assert.equal(overlay.region_x, panel.region_x)
    assert.equal(overlay.region_y, panel.region_y)
    assert.equal(overlay.state, panel.state)
    assert.equal(overlay.habitat_pressure, panel.habitat_pressure)
    assert.is_true(panel.relocation_locked)

    local frame = player().gui.left[PANEL_NAME]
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
end)
