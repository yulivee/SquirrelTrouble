-- Behavioral tests for scripts/incidents/module.lua. Squirrels are hurt and
-- killed through real Factorio damage and die calls with a character as the
-- cause, so the runtime dispatch reaches the incident entry point.

local constants = require("scripts.constants")
local incidents = require("scripts.incidents.module")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 2600, y = 2400}
local spawned_entities

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

local function track_entity(entity)
  if entity then
    spawned_entities[#spawned_entities + 1] = entity
  end

  return entity
end

local function square_area(origin, radius)
  return {
    left_top = {x = origin.x - radius, y = origin.y - radius},
    right_bottom = {x = origin.x + radius, y = origin.y + radius}
  }
end

local function prepare_origin()
  surface().request_to_generate_chunks(ORIGIN, 3)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for x = ORIGIN.x - 32, ORIGIN.x + 32 do
    for y = ORIGIN.y - 32, ORIGIN.y + 32 do
      tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
    end
  end
  surface().set_tiles(tiles, true)

  for _, entity in ipairs(surface().find_entities_filtered({area = square_area(ORIGIN, 32)})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

local function spawn_forest()
  for index = 1, 18 do
    track_entity(surface().create_entity({
      name = "tree-01",
      position = {
        x = ORIGIN.x + (((index - 1) % 6) * 4),
        y = ORIGIN.y + (math.floor((index - 1) / 6) * 4)
      }
    }))
  end
end

local function reset_incident_storage()
  storage.regions = {}
  storage.squirrel_incidents = {}
  storage.next_squirrel_incident_id = 1
  storage.squirrel_damage_attribution = {}
  storage.squirrel_retaliation = {}
  storage.squirrel_retaliation_feedback = {}
end

local function clear_chart_tags()
  for _, tag in ipairs(player().force.find_chart_tags(surface())) do
    if tag.valid then
      tag.destroy()
    end
  end
end

local function spawn_squirrel()
  spawn_forest()
  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y)
  local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(squirrel_entity)
  assert.equal(constants.names.squirrel, squirrel_entity.name)
  return squirrel_id, squirrel_entity
end

local function recorded_incidents()
  return remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index)
end

local function fresh_region_report(position)
  return regions.get_region_report_at_position(surface(), position, {fresh = true})
end

describe("incidents", function()
  before_each(function()
    spawned_entities = {}
    reset_incident_storage()
    prepare_origin()
  end)

  after_each(function()
    for _, entity in ipairs(spawned_entities) do
      if entity.valid then
        entity.destroy()
      end
    end

    for _, entity in ipairs(surface().find_entities_filtered({area = square_area(ORIGIN, 64)})) do
      if entity.valid and entity.type ~= "character" then
        entity.destroy()
      end
    end

    clear_chart_tags()
    reset_incident_storage()
  end)

  it("records one rough-handling incident and one region note when a character damages a squirrel", function()
    local _, squirrel_entity = spawn_squirrel()
    local position = squirrel_entity.position

    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)

    local all = recorded_incidents()
    assert.equal(1, #all)
    assert.equal("rough-handling", all[1].kind)
    assert.equal(player().index, all[1].player_index)
    assert.equal(1, fresh_region_report(position).recent_rough_handling)
  end)

  it("records no second rough-handling incident for a second hit inside the cooldown window", function()
    local squirrel_id, squirrel_entity = spawn_squirrel()
    local position = squirrel_entity.position

    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)
    local hurt_entity = squirrels.entity_for_squirrel_id(squirrel_id)
    assert.equal(squirrel_entity.unit_number, hurt_entity.unit_number)
    assert.is_true(hurt_entity.damage(1, player().force, nil, player().character, player().character) > 0)

    assert.equal(1, #recorded_incidents())
    assert.equal(1, fresh_region_report(position).recent_rough_handling)
  end)

  it("records one kill incident when a character kills a squirrel", function()
    local _, squirrel_entity = spawn_squirrel()
    local position = squirrel_entity.position

    assert.is_true(squirrel_entity.die(player().force, player().character))

    local all = recorded_incidents()
    assert.equal(1, #all)
    assert.equal("death", all[1].kind)
    assert.equal(player().index, all[1].player_index)
    assert.equal(1, fresh_region_report(position).recent_squirrel_deaths)
  end)

  it("returns the incident from the entry point and makes the hurt squirrel flee", function()
    local squirrel_id, squirrel_entity = spawn_squirrel()

    local incident = incidents.report("rough-handling", surface(), squirrel_entity.position, player(), game.tick, {
      entity = squirrel_entity
    })

    assert.is_table(incident)
    assert.equal("rough-handling", incident.kind)
    assert.equal(player().index, incident.player_index)
    assert.equal(surface().index, incident.surface_index)
    assert.same({incident}, recorded_incidents())
    assert.equal("flee", squirrels.snapshot(squirrel_id).mode)
    assert.is_nil(incidents.report("rough-handling", surface(), squirrel_entity.position, player(), game.tick, {
      entity = squirrels.entity_for_squirrel_id(squirrel_id)
    }))
  end)
end)
