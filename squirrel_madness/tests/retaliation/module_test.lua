-- Behavioral tests for scripts/retaliation/module.lua. A squirrel dies in the
-- real world with a character as the cause, and the test reads the result
-- through retaliation's own state view, not through the debug remote.

local constants = require("scripts.constants")
local retaliation = require("scripts.retaliation.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 2400, y = 2400}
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

local function reset_retaliation_storage()
  storage.squirrel_incidents = {}
  storage.next_squirrel_incident_id = 1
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

local function custom_alert_count()
  local count = 0
  for _, alerts_by_type in pairs(player().get_alerts({type = defines.alert_type.custom})) do
    for _, alerts in pairs(alerts_by_type) do
      count = count + #alerts
    end
  end

  return count
end

describe("retaliation", function()
  before_each(function()
    spawned_entities = {}
    reset_retaliation_storage()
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
    reset_retaliation_storage()
  end)

  it("queues a wave from the nearest spawner when a character kills a squirrel", function()
    spawn_forest()
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
    assert.is_not_nil(squirrel_entity)

    local spawner = track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel_entity.position.x + 18, y = squirrel_entity.position.y --[[@as number]]},
      force = game.forces.enemy
    }))

    assert.is_true(squirrel_entity.die(player().force, player().character))

    local state = retaliation.state(surface().index, player().index)
    assert.equal(constants.retaliation_death_severity, state.total_severity)
    assert.equal(1, #state.recent_incidents)
    assert.is_table(state.pending_wave)
    assert.equal("death", state.pending_wave.trigger)
    assert.equal(spawner.unit_number, state.pending_wave.source_unit_number)
  end)

  it("keeps the other death-site pins when an entry expires whose pin the player removed", function()
    spawn_forest()
    for _, offset in ipairs({6, 14}) do
      local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + offset, ORIGIN.y) --[[@as integer]]
      local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
      assert.is_not_nil(squirrel_entity)
      assert.is_true(squirrel_entity.die(player().force, player().character))
    end

    local entries = storage.squirrel_retaliation_feedback ---@type table[]
    assert.equal(2, #entries)
    local removed_pin, kept_pin = entries[1].tag, entries[2].tag
    entries[2].expires_tick = entries[1].expires_tick + 1

    removed_pin.destroy()
    assert.equal(1, retaliation.process_feedback_expiry(entries[1].expires_tick))
    assert.is_true(kept_pin.valid)
  end)

  it("removes the revenge-source alert when its entry expires", function()
    player().remove_alert({type = defines.alert_type.custom})
    spawn_forest()
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, ORIGIN.x + 6, ORIGIN.y) --[[@as integer]]
    local squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
    assert.is_not_nil(squirrel_entity)
    track_entity(surface().create_entity({
      name = "biter-spawner",
      position = {x = squirrel_entity.position.x + 18, y = squirrel_entity.position.y --[[@as number]]},
      force = game.forces.enemy
    }))

    assert.is_true(squirrel_entity.die(player().force, player().character))
    assert.equal(1, custom_alert_count())

    retaliation.process_feedback_expiry(game.tick + constants.retaliation_feedback_duration)
    assert.equal(0, custom_alert_count())
  end)
end)
