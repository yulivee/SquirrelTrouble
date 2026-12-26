local constants = require("scripts.constants")
local regions = require("scripts.regions.module")

local ORIGIN = {x = 1568, y = 144}
local TREE_NAME = "tree-01"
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

---@param origin MapPosition
local function prepare_origin(origin)
  surface().request_to_generate_chunks(origin, 3)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for x = origin.x - 32, origin.x + 32 do
    for y = origin.y - 32, origin.y + 32 do
      tiles[#tiles + 1] = {
        name = "grass-1",
        position = {x = x, y = y}
      }
    end
  end
  surface().set_tiles(tiles, true)

  for _, entity in ipairs(surface().find_entities_filtered({area = square_area(origin, 32)})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

---@param count integer
---@param origin MapPosition
---@param spacing number?
---@return LuaEntity[]
local function spawn_forest(count, origin, spacing)
  local trees = {}
  local step = spacing or 4

  for index = 1, count do
    local x = origin.x + (((index - 1) % 6) * step)
    local y = origin.y + (math.floor((index - 1) / 6) * step)
    trees[#trees + 1] = track_entity(surface().create_entity({
      name = TREE_NAME,
      position = {x = x, y = y}
    }))
  end

  return trees
end

---@param region_x integer
---@param region_y integer
---@param spacing number?
---@return LuaEntity[]
local function fill_region_with_forest(region_x, region_y, spacing)
  local area = regions.region_area(region_x, region_y)
  local trees = {}
  local step = spacing or 5

  for x = area.left_top.x + 4, area.right_bottom.x - 4, step do
    for y = area.left_top.y + 4, area.right_bottom.y - 4, step do
      trees[#trees + 1] = track_entity(surface().create_entity({
        name = TREE_NAME,
        position = {x = x, y = y}
      }))
    end
  end

  return trees
end

---@param report SquirrelDebugReport
---@param squirrel_id integer
---@return SquirrelReportEntry?
local function find_squirrel(report, squirrel_id)
  for _, squirrel in ipairs(report.squirrels or {}) do
    if squirrel.squirrel_id == squirrel_id then
      return squirrel
    end
  end

  return nil
end

---@param squirrel_id integer
---@return LuaEntity?
---@return SquirrelReportEntry?
local function find_squirrel_entity(squirrel_id)
  local report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index) --[[@as SquirrelDebugReport]]
  local squirrel = find_squirrel(report, squirrel_id)
  if not squirrel then
    return nil, nil
  end

  local entity = surface().find_entities_filtered({
    position = squirrel.position,
    name = constants.squirrel_entity_name_list,
    limit = 1
  })[1]

  return entity, squirrel
end

---@param state RetaliationState?
---@return LuaEntity[]
local function launched_wave_units(state)
  local units = {}
  local wave = state and state.last_wave or nil
  if not (wave and wave.source_position and wave.target_position) then
    return units
  end

  local search_radius = constants.retaliation_wave_spawn_search_radius + constants.retaliation_wave_spawn_radius + 4
  for _, entity in ipairs(surface().find_entities_filtered({
    area = square_area(wave.source_position, search_radius),
    force = game.forces.enemy,
    type = "unit"
  })) do
    if entity.valid and entity.commandable and entity.commandable.has_command then
      local command = entity.commandable.command
      if command
        and command.type == defines.command.attack_area
        and command.destination
        and command.destination.x == wave.target_position.x
        and command.destination.y == wave.target_position.y
      then
        units[#units + 1] = entity
      end
    end
  end

  return units
end

local function clear_retaliation_feedback()
  remote.call(
    constants.mod_name,
    "debug_process_retaliation_feedback_expiry",
    game.tick + constants.retaliation_feedback_duration + 1
  )
end

local function clear_chart_tags()
  for _, tag in ipairs(player().force.find_chart_tags(surface())) do
    if tag.valid then
      tag.destroy()
    end
  end
end

local function reset_runtime_storage()
  storage.regions = {}
  storage.last_refresh_tick = 0
  storage.region_refresh_queue = {}
  storage.region_refresh_enqueued = {}
  storage.player_region_centers = {}
  storage.seeded_chunks = {}
  storage.saplings = {}
  storage.next_sapling_id = 1
  storage.harvested_nut_trees = {}
  storage.next_harvested_nut_tree_id = 1
  storage.pending_entity_replacements = {}
  storage.force_tutorials = {}
  storage.feeders = {}
  storage.squirrels = {}
  storage.next_squirrel_id = 1
  storage.squirrel_stashes = {}
  storage.next_squirrel_stash_id = 1
  storage.squirrel_region_activity = {}
  storage.squirrel_target_cooldowns = {}
  storage.squirrel_region_index = {}
  storage.squirrel_entity_index = {}
  storage.squirrel_stashes_by_region = {}
  storage.squirrel_stash_target_counts = {}
  storage.squirrel_last_cleanup_tick = 0
  storage.squirrel_damage_attribution = {}
  storage.squirrel_incidents = {}
  storage.next_squirrel_incident_id = 1
  storage.squirrel_retaliation = {}
  storage.squirrel_retaliation_feedback = {}
end

local function cleanup_area()
  return {
    left_top = {x = 1500, y = 64},
    right_bottom = {x = 2000, y = 320}
  }
end

before_each(function()
  spawned_entities = {}
  surface().clear_pollution()
  clear_retaliation_feedback()
  clear_chart_tags()
  reset_runtime_storage()
  prepare_origin(ORIGIN)
  player().teleport({x = 0, y = 0}, surface())
  local inventory = player().get_main_inventory()
  if inventory then
    inventory.clear()
  end
  game.forces.player.technologies[constants.technologies.wildlife_relocation].researched = true
end)

after_each(function()
  surface().clear_pollution()
  clear_retaliation_feedback()
  clear_chart_tags()
  reset_runtime_storage()

  for _, entity in ipairs(spawned_entities or {}) do
    if entity and entity.valid then
      entity.destroy()
    end
  end

  for _, entity in ipairs(surface().find_entities_filtered({
    area = cleanup_area(),
    force = game.forces.enemy
  })) do
    if entity.valid then
      entity.destroy()
    end
  end

  for _, entity in ipairs(surface().find_entities_filtered({
    area = cleanup_area(),
    name = constants.names.squirrel
  })) do
    if entity.valid then
      entity.destroy()
    end
  end
end)

describe("milestone 5 retaliation and relocation foundation", function()
  it("keeps squirrels damageable by the player force", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = find_squirrel_entity(squirrel_id)
    local squirrel_force = game.forces[constants.squirrel_force_name]

    assert.is_not_nil(squirrel_entity)
    assert.is_not_nil(squirrel_force)
    assert.is_false(player().force.get_cease_fire(squirrel_force))
    assert.is_false(player().force.get_friend(squirrel_force))

    local before_health = squirrel_entity.health
    local dealt = squirrel_entity.damage(1, player().force, nil, player().character, player().character)
    local after_snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local active_entity = select(1, find_squirrel_entity(squirrel_id))

    assert.is_true(dealt > 0)
    assert.is_table(after_snapshot)
    assert.is_not_nil(active_entity)
    assert.is_true(active_entity.health < before_health)
  end)

  it("relocates squirrels into healthier forest and improves local trust", function()
    local origin_trees = spawn_forest(18, ORIGIN)
    local origin_coord = regions.position_to_region_coord(ORIGIN)
    fill_region_with_forest(origin_coord.x + 2, origin_coord.y, 5)

    for index = 1, 4 do
      regions.note_tree_loss(surface().index, origin_trees[index].position, 1, game.tick)
      origin_trees[index].destroy()
    end

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y)
    local before = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, ORIGIN.x, ORIGIN.y)
    local destination = remote.call(constants.mod_name, "debug_find_relocation_destination", surface().index, ORIGIN.x, ORIGIN.y)
    local incident = remote.call(constants.mod_name, "debug_relocate_squirrel", squirrel_id, player().index)
    local squirrel_report = remote.call(constants.mod_name, "debug_get_squirrel_report", surface().index) --[[@as SquirrelDebugReport]]
    local relocated = find_squirrel(squirrel_report, squirrel_id --[[@as integer]])
    local after = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, ORIGIN.x, ORIGIN.y)
    local feedback = remote.call(constants.mod_name, "debug_get_retaliation_feedback", player().index)

    assert.is_not_nil(destination)
    assert.is_table(destination.best)
    assert.equal("relocation", incident.kind)
    assert.equal(destination.best.region_x, incident.destination_region_x)
    assert.equal(destination.best.region_y, incident.destination_region_y)
    assert.is_not_nil(relocated)
    assert.equal(destination.best.region_x, relocated.region_x)
    assert.equal(destination.best.region_y, relocated.region_y)
    assert.equal(1, #feedback)
    assert.equal("relocation-destination-pin", feedback[1].kind)
    assert.equal(game.tick + constants.retaliation_feedback_duration, feedback[1].expires_tick)
    assert.is_true(after.relocation_bonus > before.relocation_bonus)
    assert.is_true(after.squirrel_trust > before.squirrel_trust)
    assert.is_true(after.squirrel_unrest < before.squirrel_unrest)
  end)

  it("keeps the player's own map tags when an expiring relocation pin handle is stale", function()
    local origin_trees = spawn_forest(18, ORIGIN)
    local origin_coord = regions.position_to_region_coord(ORIGIN)
    fill_region_with_forest(origin_coord.x + 2, origin_coord.y, 5)

    for index = 1, 4 do
      regions.note_tree_loss(surface().index, origin_trees[index].position, 1, game.tick)
      origin_trees[index].destroy()
    end

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y)
    remote.call(constants.mod_name, "debug_relocate_squirrel", squirrel_id, player().index)

    local feedback = storage.squirrel_retaliation_feedback ---@type table[]
    assert.equal("relocation-destination-pin", feedback[1].kind)
    feedback[1].tag = nil

    local player_tag = player().force.add_chart_tag(surface(), {
      position = feedback[1].position,
      text = "my marker"
    })
    assert.is_not_nil(player_tag)

    local remaining_after_expiry = remote.call(
      constants.mod_name,
      "debug_process_retaliation_feedback_expiry",
      game.tick + constants.retaliation_feedback_duration
    )

    assert.equal(0, remaining_after_expiry)
    assert.is_true(player_tag.valid)
    player_tag.destroy()
  end)

  it("attributes player rough handling without launching retaliation", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity, squirrel = find_squirrel_entity(squirrel_id)
    local before = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, squirrel.position.x, squirrel.position.y)
    local before_snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)

    local after = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, squirrel.position.x, squirrel.position.y)
    local after_snapshot = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local incidents = remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index)
    local state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index)
    local feedback = remote.call(constants.mod_name, "debug_get_retaliation_feedback", player().index)
    local launched = remote.call(constants.mod_name, "debug_process_retaliation_waves", game.tick + constants.retaliation_wave_delay)
    local incident = incidents[#incidents]

    assert.equal("rough-handling", incident.kind)
    assert.equal(constants.retaliation_step_severity, incident.severity)
    assert.is_nil(incident.revenge_source)
    assert.equal(0, state.total_severity)
    assert.is_nil(state.pending_wave)
    assert.equal(0, #feedback)
    assert.equal(0, launched.launched)
    assert.equal("flee", after_snapshot.mode)
    assert.equal(player().index, after_snapshot.feared_player_index)
    assert.is_not_nil(after_snapshot.destination)
    assert.is_true(after_snapshot.destination.x > before_snapshot.position.x)
    assert.is_true(after.rough_handling_penalty > before.rough_handling_penalty)
    assert.is_true(after.squirrel_trust < before.squirrel_trust)
  end)

  it("clears squirrel selection lock after rough handling so fleeing squirrels lose the player marker", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = select(1, find_squirrel_entity(squirrel_id))

    assert.is_not_nil(squirrel_entity)

    player().update_selected_entity(squirrel_entity.position)
    local selected = remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick)

    assert.is_not_nil(selected)
    assert.equal(squirrel_entity.unit_number, selected.unit_number)
    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)
    assert.is_nil(player().selected)
    assert.is_nil(remote.call(constants.mod_name, "debug_refresh_player_selection", player().index, game.tick))
  end)

  it("repaths fleeing squirrels away from the player for thirty seconds after rough handling", function()
    spawn_forest(18, ORIGIN)
    player().teleport(ORIGIN, surface())
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = select(1, find_squirrel_entity(squirrel_id))
    local initial = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_not_nil(squirrel_entity)
    assert.is_table(initial)
    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)

    local fleeing = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.equal("flee", fleeing.mode)
    assert.equal(constants.names.squirrel, fleeing.entity_name)
    assert.equal(player().index, fleeing.feared_player_index)
    if fleeing.destination then
      assert.is_true(fleeing.destination.x > initial.position.x)
    end

    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", constants.squirrel_flee_repath_interval)
    player().teleport({x = ORIGIN.x + 24, y = ORIGIN.y}, surface())
    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", constants.squirrel_flee_repath_interval)

    local redirected = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local player_position = player().position

    assert.equal("flee", redirected.mode)
    assert.equal(player_position.x, redirected.fear_position.x)
    assert.equal(player_position.y, redirected.fear_position.y)

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_fear_duration - (constants.squirrel_flee_repath_interval * 2) - 30
    )

    local almost_expired = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.equal("flee", almost_expired.mode)
    assert.equal(fleeing.fear_until_tick, almost_expired.fear_until_tick)
  end)

  it("keeps the same squirrel entity variant while entering flee after rough handling", function()
    spawn_forest(18, ORIGIN)
    player().teleport(ORIGIN, surface())
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = select(1, find_squirrel_entity(squirrel_id))
    local before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.damage(1, player().force, nil, player().character, player().character) > 0)

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.equal("flee", after.mode)
    assert.equal(constants.names.squirrel, after.entity_name)
    if after.destination then
      assert.is_true(after.destination.x > before.position.x)
    end
  end)

  it("attributes squirrel deaths and escalates revenge-wave selection", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity, squirrel = find_squirrel_entity(squirrel_id)
    local before = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, squirrel.position.x, squirrel.position.y)

    track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel.position.x + 18, y = squirrel.position.y},
      force = game.forces.enemy
    }))

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.die(player().force, player().character))

    local after = remote.call(constants.mod_name, "force_recompute_at_position", surface().index, squirrel.position.x, squirrel.position.y)
    local incidents = remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index)
    local state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index)
    local incident = incidents[#incidents]

    assert.equal("death", incident.kind)
    assert.equal(constants.retaliation_death_severity, incident.severity)
    assert.is_not_nil(incident.revenge_source)
    assert.equal(constants.retaliation_death_severity, state.total_severity)
    assert.equal("death", state.pending_wave.trigger)
    assert.is_true(after.squirrel_death_penalty > before.squirrel_death_penalty)
    assert.is_true(after.squirrel_unrest > before.squirrel_unrest)
    assert.is_true(after.squirrel_trust < before.squirrel_trust)
  end)

  it("creates temporary death-site and revenge-source feedback for squirrel deaths", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity, squirrel = find_squirrel_entity(squirrel_id)

    track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel.position.x + 18, y = squirrel.position.y},
      force = game.forces.enemy
    }))

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.die(player().force, player().character))

    local feedback = remote.call(constants.mod_name, "debug_get_retaliation_feedback", player().index)
    local chart_tags = player().force.find_chart_tags(surface())
    assert.equal(2, #feedback)
    assert.equal("death-site-pin", feedback[1].kind)
    assert.equal("revenge-source-alert", feedback[2].kind)
    assert.equal(game.tick + constants.retaliation_feedback_duration, feedback[1].expires_tick)
    assert.equal(game.tick + constants.retaliation_feedback_duration, feedback[2].expires_tick)
    assert.equal(1, #chart_tags)
    assert.equal("Squirrel death site", chart_tags[1].text)

    local remaining_before_expiry = remote.call(
      constants.mod_name,
      "debug_process_retaliation_feedback_expiry",
      game.tick + constants.retaliation_feedback_duration - 1
    )
    assert.equal(2, remaining_before_expiry)

    local remaining_after_expiry = remote.call(
      constants.mod_name,
      "debug_process_retaliation_feedback_expiry",
      game.tick + constants.retaliation_feedback_duration
    )
    local final_feedback = remote.call(constants.mod_name, "debug_get_retaliation_feedback", player().index)
    local final_chart_tags = player().force.find_chart_tags(surface())

    assert.equal(0, remaining_after_expiry)
    assert.equal(0, #final_feedback)
    assert.equal(0, #final_chart_tags)
  end)

  it("clears death-site pins even when the stored tag handle is stale", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity, squirrel = find_squirrel_entity(squirrel_id)

    track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel.position.x + 18, y = squirrel.position.y},
      force = game.forces.enemy
    }))

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.die(player().force, player().character))

    local feedback = storage.squirrel_retaliation_feedback ---@type table[]
    assert.equal("death-site-pin", feedback[1].kind)
    feedback[1].tag = nil
    feedback[1].tag_number = nil

    local remaining_after_expiry = remote.call(
      constants.mod_name,
      "debug_process_retaliation_feedback_expiry",
      game.tick + constants.retaliation_feedback_duration
    )
    local final_chart_tags = player().force.find_chart_tags(surface())

    assert.equal(0, remaining_after_expiry)
    assert.equal(0, #final_chart_tags)
  end)

  it("launches a bounded revenge wave at the incident hotspot", function()
    spawn_forest(18, ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity, squirrel = find_squirrel_entity(squirrel_id)

    track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel.position.x + 18, y = squirrel.position.y},
      force = game.forces.enemy
    }))

    assert.is_not_nil(squirrel_entity)
    assert.is_true(squirrel_entity.die(player().force, player().character))

    local before_delay = remote.call(constants.mod_name, "debug_process_retaliation_waves", game.tick + constants.retaliation_wave_delay - 1)
    local before_state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index)

    assert.equal(0, before_delay.launched)
    assert.is_not_nil(before_state.pending_wave)

    local launched = remote.call(constants.mod_name, "debug_process_retaliation_waves", game.tick + constants.retaliation_wave_delay)
    local after_state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index) --[[@as RetaliationState]]
    local units = launched_wave_units(after_state)

    assert.equal(1, launched.launched)
    assert.is_nil(after_state.pending_wave)
    assert.is_table(after_state.last_wave)
    assert.equal("death", after_state.last_wave.trigger)
    assert.equal("launched", after_state.last_wave.status)
    assert.is_true(after_state.last_wave.unit_count >= 1)
    assert.is_true(after_state.last_wave.unit_count <= constants.retaliation_wave_max_members)
    assert.equal(after_state.last_wave.unit_count, #units)

    for _, unit in ipairs(units) do
      local command = unit.commandable.command

      assert.equal(game.forces.enemy, unit.force)
      assert.is_true(unit.commandable.has_command)
      assert.equal(defines.command.attack_area, command.type)
      assert.equal(squirrel.position.x, command.destination.x)
      assert.equal(squirrel.position.y, command.destination.y)
      assert.equal(constants.retaliation_wave_attack_radius, command.radius)
    end

    local second_launch = remote.call(constants.mod_name, "debug_process_retaliation_waves", game.tick + constants.retaliation_wave_delay + 30)
    local final_state = remote.call(constants.mod_name, "debug_get_retaliation_state", surface().index, player().index)

    assert.equal(0, second_launch.launched)
    assert.equal(after_state.last_wave.unit_count, final_state.last_wave.unit_count)
  end)
end)
