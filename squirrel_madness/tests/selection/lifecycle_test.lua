-- Behavioral tests for scripts/selection/lifecycle.lua through the real
-- selection: what a player sees appears, changes and goes away together with
-- the selected entity.

local constants = require("scripts.constants")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3400, y = 3000}
local SURVEY_PANEL = "squirrel_madness_survey_station_panel"
local spawned ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

---@param name string
---@param x_offset number
---@return LuaEntity
local function spawn(name, x_offset)
  local entity = surface().create_entity({
    name = name,
    position = {x = ORIGIN.x + x_offset, y = ORIGIN.y},
    force = game.forces.player
  })
  assert.is_not_nil(entity)
  ---@cast entity -?
  spawned[#spawned + 1] = entity
  return entity
end

---@param entity LuaEntity?
local function select(entity)
  player().selected = entity
  assert.equal(entity, player().selected)
  selection.update_for_player(player(), game.tick)
end

---@param render_ids integer[]
---@return boolean
local function all_drawn(render_ids)
  for _, render_id in ipairs(render_ids) do
    local object = rendering.get_object_by_id(render_id)
    if not (object and object.valid) then
      return false
    end
  end
  return #render_ids > 0
end

---@param render_ids integer[]
---@return boolean
local function none_drawn(render_ids)
  for _, render_id in ipairs(render_ids) do
    local object = rendering.get_object_by_id(render_id)
    if object and object.valid then
      return false
    end
  end
  return true
end

describe("selection lifecycle", function()
  before_each(function()
    spawned = {}
    storage.regions = {}
    selection.reset()
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
    for _, entity in ipairs(surface().find_entities_filtered({position = ORIGIN, radius = 20})) do
      if entity.valid and entity.type ~= "character" then
        entity.destroy()
      end
    end
    local tiles = {}
    for x = -12, 12 do
      for y = -4, 4 do
        tiles[#tiles + 1] = {name = "grass-1", position = {x = ORIGIN.x + x, y = ORIGIN.y + y}}
      end
    end
    surface().set_tiles(tiles, true)
  end)

  after_each(function()
    player().selected = nil
    selection.reset()
    for _, entity in ipairs(spawned) do
      if entity.valid then
        entity.destroy()
      end
    end
    storage.regions = {}
  end)

  it("replaces what the player sees when another kind of entity is selected", function()
    local station = spawn(constants.names.survey_station, -6)
    local feeder = spawn(constants.names.steel_feeder, 6)

    select(station)
    local station_ids = selection.survey.state(player().index).render_ids
    assert.is_true(all_drawn(station_ids))
    assert.is_not_nil(player().gui.left[SURVEY_PANEL])

    select(feeder)
    assert.is_true(none_drawn(station_ids))
    assert.is_nil(player().gui.left[SURVEY_PANEL])
    assert.is_nil(selection.survey.state(player().index))
    assert.is_true(all_drawn(selection.feeder.state(player().index).render_ids))
  end)

  it("replaces the station panel with the squirrel panel when a squirrel is selected", function()
    select(spawn(constants.names.survey_station, -6))
    assert.is_not_nil(player().gui.left[SURVEY_PANEL])

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel = squirrels.entity_for_squirrel_id(squirrel_id)
    assert.is_not_nil(squirrel)
    spawned[#spawned + 1] = squirrel
    select(squirrel)

    assert.is_nil(player().gui.left[SURVEY_PANEL])
    assert.is_not_nil(player().gui.left["squirrel_madness_selected_squirrel_panel"])
  end)

  it("removes everything when the player selects nothing", function()
    select(spawn(constants.names.steel_feeder, 0))
    local render_ids = selection.feeder.state(player().index).render_ids

    select(nil)

    assert.is_true(none_drawn(render_ids))
    assert.is_nil(selection.feeder.state(player().index))
  end)

  it("does not pile up shapes or panel lines when it refreshes", function()
    select(spawn(constants.names.survey_station, 0))
    local before = selection.survey.state(player().index)
    local lines = #player().gui.left[SURVEY_PANEL].children[1].children

    selection.survey.refresh_all(game.tick)

    local after = selection.survey.state(player().index)
    assert.is_true(none_drawn(before.render_ids))
    assert.is_true(all_drawn(after.render_ids))
    assert.equal(before.render_count, after.render_count)
    assert.equal(1, #player().gui.left[SURVEY_PANEL].children)
    assert.equal(lines, #player().gui.left[SURVEY_PANEL].children[1].children)
  end)

  it("clears the player's view when the selected entity is removed", function()
    local station = spawn(constants.names.survey_station, 0)
    select(station)
    local render_ids = selection.survey.state(player().index).render_ids

    selection.survey.clear_entity(station)

    assert.is_true(none_drawn(render_ids))
    assert.is_nil(player().gui.left[SURVEY_PANEL])
  end)

  it("keeps the feeder circles in storage, so that a loaded save can remove them", function()
    select(spawn(constants.names.steel_feeder, 0))

    local record = (storage.feeder_selection_overlays or {})[player().index]
    assert.is_table(record)
    assert.is_true(all_drawn(record.render_ids))
  end)
end)
