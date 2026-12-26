-- Behavioral tests for scripts/incidents/module.lua. Squirrels are hurt and
-- killed through real Factorio damage and die calls with a character as the
-- cause, so the runtime dispatch reaches the incident entry point.

local constants = require("scripts.constants")
local incidents = require("scripts.incidents.module")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 2600, y = 2400}
local spawned_entities ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

---@param entity LuaEntity?
---@return LuaEntity?
local function track_entity(entity)
  if entity then
    spawned_entities[#spawned_entities + 1] = entity
  end

  return entity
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
  local trees = {}
  for index = 1, 18 do
    trees[index] = track_entity(surface().create_entity({
      name = "tree-01",
      position = {
        x = ORIGIN.x + (((index - 1) % 6) * 4),
        y = ORIGIN.y + (math.floor((index - 1) / 6) * 4)
      }
    }))
  end

  return trees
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
  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
  local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(squirrel_entity)
  ---@cast squirrel_entity -?
  assert.equal(constants.names.squirrel, squirrel_entity.name)
  return squirrel_id, squirrel_entity
end

---@param region_x integer
---@param region_y integer
local function fill_region_with_forest(region_x, region_y)
  local area = regions.region_area(region_x, region_y)
  surface().request_to_generate_chunks({
    x = (area.left_top.x + area.right_bottom.x) / 2,
    y = (area.left_top.y + area.right_bottom.y) / 2
  }, 2)
  surface().force_generate_chunk_requests()

  for x = area.left_top.x + 4, area.right_bottom.x - 4, 5 do
    for y = area.left_top.y + 4, area.right_bottom.y - 4, 5 do
      track_entity(surface().create_entity({name = "tree-01", position = {x = x, y = y}}))
    end
  end
end

-- Spawns a squirrel in a damaged origin forest with a healthy forest two
-- regions east, so a relocation has a destination and raises origin trust.
---@return integer
---@return LuaEntity
local function spawn_squirrel_for_relocation()
  local origin_trees = spawn_forest()
  local origin_coord = regions.position_to_region_coord(ORIGIN)
  fill_region_with_forest(origin_coord.x + 2, origin_coord.y)

  for index = 1, 4 do
    regions.note_tree_loss(surface().index, origin_trees[index].position, 1, game.tick)
    origin_trees[index].destroy()
  end

  local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
  local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.is_not_nil(squirrel_entity)
  ---@cast squirrel_entity -?
  return squirrel_id, squirrel_entity
end

---@param squirrel_id integer
local function track_relocated_squirrel(squirrel_id)
  track_entity(squirrels.entity_for_squirrel_id(squirrel_id))
end

---@return table[]
local function recorded_incidents()
  local recorded = remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index) ---@type any
  return recorded
end

---@param position MapPosition
---@return RegionReport
local function fresh_region_report(position)
  return regions.get_region_report_at_position(surface(), position, {fresh = true})
end

describe("incidents", function()
  local relocation_researched

  before_each(function()
    relocation_researched = player().force.technologies[constants.technologies.wildlife_relocation].researched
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
    player().selected = nil
    player().force.technologies[constants.technologies.wildlife_relocation].researched = relocation_researched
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

  it("forgets the rough handling of a squirrel when the cooldown window is over", function()
    local _, squirrel_entity = spawn_squirrel()
    local tick = game.tick
    assert.is_table(incidents.report("rough-handling", surface(), squirrel_entity.position, player(), tick, {
      entity = squirrel_entity
    }))

    incidents.forget_expired_rough_handling(tick + constants.squirrel_damage_attribution_cooldown - 1)
    assert.equal(1, table_size(storage.squirrel_damage_attribution))

    incidents.forget_expired_rough_handling(tick + constants.squirrel_damage_attribution_cooldown)
    assert.equal(0, table_size(storage.squirrel_damage_attribution))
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

  it("forgets a kill after the retaliation window and leaves the retaliation as it is", function()
    local _, squirrel_entity = spawn_squirrel()
    assert.is_true(squirrel_entity.die(player().force, player().character))
    local tick = recorded_incidents()[1].tick

    incidents.forget_expired_incidents(tick + constants.retaliation_window)
    assert.equal(1, #recorded_incidents())

    incidents.forget_expired_incidents(tick + constants.retaliation_window + 1)
    assert.equal(0, #recorded_incidents())
    local state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index)
    assert.equal(1, #state.recent_incidents)
    assert.equal(constants.retaliation_death_severity, state.total_severity)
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

  it("raises origin trust and returns a relocation incident when the relocation handler moves the selected squirrel", function()
    player().force.technologies[constants.technologies.wildlife_relocation].researched = true
    local squirrel_id, squirrel_entity = spawn_squirrel_for_relocation()
    local before = fresh_region_report(ORIGIN)
    player().selected = squirrel_entity
    assert.equal(squirrel_entity, player().selected)

    local incident = incidents.relocate_selected_squirrel(player(), game.tick)
    track_relocated_squirrel(squirrel_id)

    assert.is_table(incident)
    assert.equal("relocation", incident.kind)
    assert.equal(player().index, incident.player_index)
    assert.same({incident}, recorded_incidents())
    assert.is_true(fresh_region_report(ORIGIN).squirrel_trust > before.squirrel_trust)
  end)

  it("relocates the squirrel and returns a relocation incident from the entry point", function()
    local squirrel_id = spawn_squirrel_for_relocation()
    local origin_coord = regions.position_to_region_coord(ORIGIN)
    local before = fresh_region_report(ORIGIN)

    local incident = incidents.report("relocation", surface(), squirrels.snapshot(squirrel_id).position, player(), game.tick, {
      squirrel_id = squirrel_id
    })
    track_relocated_squirrel(squirrel_id)

    assert.is_table(incident)
    assert.equal("relocation", incident.kind)
    assert.equal(origin_coord.x, incident.region_x)
    assert.equal(origin_coord.y, incident.region_y)
    assert.same({incident}, recorded_incidents())
    local relocated = squirrels.snapshot(squirrel_id)
    assert.equal(incident.destination_region_x, relocated.region_x)
    assert.equal(incident.destination_region_y, relocated.region_y)
    assert.is_true(fresh_region_report(ORIGIN).squirrel_trust > before.squirrel_trust)
  end)

  it("notes the squirrel death in the region but records no incident when the killer has no player", function()
    local position = {x = ORIGIN.x + 6, y = ORIGIN.y} --[[@as MapPosition]]

    assert.is_nil(incidents.report("death", surface(), position, nil, game.tick))

    assert.equal(0, #recorded_incidents())
    assert.equal(1, fresh_region_report(position).recent_squirrel_deaths)
  end)

  it("returns nil and moves nothing when a relocation has no squirrel id", function()
    local squirrel_id = spawn_squirrel_for_relocation()
    local before = squirrels.snapshot(squirrel_id)

    assert.is_nil(incidents.report("relocation", surface(), before.position, player(), game.tick, nil))

    assert.equal(0, #recorded_incidents())
    local after = squirrels.snapshot(squirrel_id)
    assert.equal(before.region_x, after.region_x)
    assert.equal(before.region_y, after.region_y)
  end)

  it("gives a kill the mourning message and rough handling the harm warning", function()
    local _, hurt = spawn_squirrel()
    assert.is_true(hurt.damage(1, player().force, nil, player().character, player().character) > 0)
    local _, killed = spawn_squirrel()
    assert.is_true(killed.die(player().force, player().character))

    local keys = {}
    for _, incident in ipairs(recorded_incidents()) do
      keys[incident.kind] = incident.message_key
    end

    assert.equal("message.squirrel-madness-squirrel-harmed-warning", keys["rough-handling"])
    assert.equal("message.squirrel-madness-squirrel-killed-warning", keys["death"])
  end)

  it("charts the destination of a relocation", function()
    local squirrel_id, squirrel_entity = spawn_squirrel_for_relocation()
    local force = player().force
    force.clear_chart(surface())

    local incident = incidents.report(
      "relocation", surface(), squirrel_entity.position, player(), game.tick, {squirrel_id = squirrel_id}
    )
    track_relocated_squirrel(squirrel_id)

    assert.is_table(incident)
    assert.is_true(force.is_chunk_charted(surface(), {
      x = math.floor(incident.destination_position.x / 32),
      y = math.floor(incident.destination_position.y / 32)
    }))
  end)

  it("records rough handling when the engineer steps on a squirrel", function()
    async(120)
    local _, squirrel_entity = spawn_squirrel()
    local start_position = player().physical_position
    player().teleport(squirrel_entity.position)

    after_ticks(3, function()
      local incident_count = table_size(storage.squirrel_incidents)
      player().teleport(start_position)

      assert.equal(1, incident_count)
      done()
    end)
  end)

  it("records no rough handling when only the map view moves over a squirrel", function()
    async(120)
    local _, squirrel_entity = spawn_squirrel()
    local map_player = player()
    local engineer = map_player.character
    local engineer_position = map_player.physical_position

    ---@param position MapPosition
    local function view_from(position)
      map_player.set_controller({type = defines.controllers.remote, surface = surface(), position = position})
    end

    view_from({x = squirrel_entity.position.x + 10, y = squirrel_entity.position.y --[[@as number]]})

    after_ticks(2, function()
      view_from(squirrel_entity.position)

      after_ticks(3, function()
        local view_position = map_player.position
        local physical_position = map_player.physical_position
        local incident_count = table_size(storage.squirrel_incidents)
        map_player.set_controller({type = defines.controllers.character, character = engineer})

        assert.are_not.same(engineer_position, view_position)
        assert.are.same(engineer_position, physical_position)
        assert.equal(0, incident_count)
        done()
      end)
    end)
  end)

  it("lets a hurt squirrel flee from the engineer, not from the map view", function()
    async(120)
    local squirrel_id, squirrel_entity = spawn_squirrel()
    local map_player = player()
    local engineer = map_player.character
    local engineer_position = map_player.physical_position
    squirrel_entity.damage(1, map_player.force, "physical", engineer)
    map_player.set_controller({
      type = defines.controllers.remote,
      surface = surface(),
      position = {x = squirrel_entity.position.x + 10, y = squirrel_entity.position.y --[[@as number]]}
    })

    after_ticks(constants.squirrel_flee_repath_interval * 2, function()
      local snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
      map_player.set_controller({type = defines.controllers.character, character = engineer})

      assert.are.same(engineer_position, snapshot.fear_position)
      done()
    end)
  end)
end)
