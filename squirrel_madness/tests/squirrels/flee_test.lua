-- Behavioral tests for scripts/squirrels/flee.lua. A real squirrel chooses its way on the real surface:
-- how long the fear lasts, where the squirrel runs, and when it is stuck.

local belt_ops = require("scripts.squirrels.belt")
local constants = require("scripts.constants")
local excursion = require("scripts.squirrels.excursion")
local flee = require("scripts.squirrels.flee")
local target_ops = require("scripts.squirrels.target")

-- The squirrel stands in the middle of a tile. The tests give all other places in tiles from there.
local START = {x = 5200.5, y = 5200.5}
local FIELD_RADIUS = 8

local squirrel ---@type LuaEntity

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

---@param dx number
---@param dy number
---@return MapPosition.struct
local function at(dx, dy)
  return {x = START.x + dx, y = START.y + dy}
end

local function clear_field()
  local corner, opposite = at(-FIELD_RADIUS, -FIELD_RADIUS), at(FIELD_RADIUS, FIELD_RADIUS)
  for _, entity in ipairs(surface().find_entities({corner, opposite})) do
    entity.destroy()
  end
end

-- Fills the field with walls and leaves only the given tiles free.
---@param free_tiles number[][]
local function wall_in(free_tiles)
  local free = {["0:0"] = true}
  for _, tile in ipairs(free_tiles) do
    free[tile[1] .. ":" .. tile[2]] = true
  end

  for dx = -6, 6 do
    for dy = -6, 6 do
      if not free[dx .. ":" .. dy] then
        surface().create_entity({name = "stone-wall", position = at(dx, dy), force = "player"})
      end
    end
  end
end

local function set_up()
  surface().request_to_generate_chunks(START, 1)
  surface().force_generate_chunk_requests()

  local tiles = {}
  for dx = -FIELD_RADIUS, FIELD_RADIUS do
    for dy = -FIELD_RADIUS, FIELD_RADIUS do
      tiles[#tiles + 1] = {name = "grass-1", position = at(dx, dy)}
    end
  end
  surface().set_tiles(tiles, true)
  clear_field()

  squirrel = surface().create_entity({name = constants.names.squirrel, position = START, force = "neutral"}) --[[@as LuaEntity]]
  assert.is_not_nil(squirrel)
end

---@param home MapPosition.struct?
---@return SquirrelRecord
local function new_record(home)
  return {
    squirrel_id = 10,
    surface_index = surface().index,
    home_position = home or at(0, 0),
    mode = "idle"
  } --[[@as SquirrelRecord]]
end

---@param expected MapPosition
---@param actual MapPosition?
local function assert_position(expected, actual)
  assert.is_not_nil(actual)
  assert.is_true(
    math.abs(expected.x - actual.x) < 0.01 and math.abs(expected.y - actual.y) < 0.01,
    ("expected %.2f, %.2f but got %.2f, %.2f"):format(
      expected.x - START.x, expected.y - START.y, actual.x - START.x, actual.y - START.y
    )
  )
end

---@param expected MapPosition
local function assert_walks_to(expected)
  local command = squirrel.commandable.command
  assert.equal(defines.command.go_to_location, command.type)
  assert_position(expected, command.destination)
end

local function assert_stopped()
  assert.equal(defines.command.stop, squirrel.commandable.command.type)
end

---@param record SquirrelRecord
---@param entity LuaEntity
local function assert_shows_cargo(record, entity)
  assert.is_not_nil(record.render_id)
  assert.equal(entity, record.render_id.target.entity)
end

describe("squirrels.flee fear", function()
  before_each(set_up)
  after_each(clear_field)

  -- In remote view, position is the place on the map, and physical_position is the engineer.
  ---@return LuaPlayer
  local function engineer()
    return {valid = true, index = 3, position = at(50, 50), physical_position = at(-2, 1)} --[[@as LuaPlayer]]
  end

  it("lasts 30 seconds and then leaves no trace", function()
    local record = new_record()

    assert.equal(2800, flee.set_squirrel_fear(record, engineer(), 1000))
    assert_position(at(-2, 1), flee.current_fear_position(record, 2799))

    record.flee_goal_position = at(32, 0)
    assert.is_nil(flee.current_fear_position(record, 2800))
    assert.is_nil(record.feared_player_index)
    assert.is_nil(record.fear_until_tick)
    assert.is_nil(record.fear_position)
    assert.is_nil(record.flee_goal_position)
  end)

  it("is over when nobody looked at the squirrel in the moment it ended", function()
    local record = new_record()
    flee.set_squirrel_fear(record, engineer(), 1000)

    assert.is_nil(flee.current_fear_position(record, 2900))
  end)

  it("starts the 30 seconds again when the engineer scares the squirrel again", function()
    local record = new_record()
    flee.set_squirrel_fear(record, engineer(), 1000)

    assert.equal(4500, flee.set_squirrel_fear(record, engineer(), 2700))
    assert_position(at(-2, 1), flee.current_fear_position(record, 4499))
  end)

  it("follows the engineer and remembers the last place it saw", function()
    local player = game.players[1]
    local position_before = player.position
    local record = new_record()
    flee.set_squirrel_fear(record, engineer(), 1000)

    -- Outside of the field, because clear_field would also destroy the engineer.
    player.teleport(at(20, 6), surface())
    record.feared_player_index = player.index
    local seen = flee.current_fear_position(record, 1100)
    player.teleport(position_before, surface())

    assert_position(at(20, 6), seen)

    -- This player does not exist.
    record.feared_player_index = 99
    assert_position(at(20, 6), flee.current_fear_position(record, 1200))
  end)

  it("needs an engineer who exists", function()
    local record = new_record()
    local gone = engineer()
    gone.valid = false

    assert.is_nil(flee.set_squirrel_fear(record, nil, 1000))
    assert.is_nil(flee.set_squirrel_fear(record, gone, 1000))
    assert.is_nil(flee.set_squirrel_fear(nil, engineer(), 1000))
    assert.is_nil(record.fear_until_tick)
    assert.is_nil(flee.current_fear_position(record, 1000))
    assert.is_nil(flee.current_fear_position(nil, 1000))
  end)
end)

describe("squirrels.flee flight", function()
  before_each(set_up)
  after_each(clear_field)

  it("runs toward home, one step at a time", function()
    local record = new_record(at(20, 0))
    record.carrying = {name = "iron-plate", count = 1}
    flee.start_flee(record, squirrel, 1000, at(-3, 0))

    assert_position(at(32, 0), record.flee_goal_position)
    assert_position(at(4, 0), record.destination)
    assert_walks_to(at(4, 0))
    assert_shows_cargo(record, squirrel)
  end)

  it("runs straight away from the engineer when it is at home", function()
    local record = new_record()
    flee.start_flee(record, squirrel, 1000, at(-3, -4))

    assert_position(at(19.2, 25.6), record.flee_goal_position)
    assert_position(at(2, 3), record.destination)
  end)

  it("picks a direction from its number and step when the engineer stands on it at home", function()
    local record = new_record()
    record.roam_step = 4
    flee.start_flee(record, squirrel, 1000, at(0, 0))

    -- 10 * 67 + 5 * 31 = 825, which is 105 degrees.
    assert_position(at(-8.28, 30.91), record.flee_goal_position)
  end)

  it("runs past an engineer who blocks the way home, and gets no closer", function()
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(2, -1))

    -- Two tiles straight ahead are nearer to home, but not farther from the engineer.
    assert_position(at(3, 2), record.destination)
  end)

  it("dodges to its right when the engineer stands exactly in its way", function()
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(2, 0))

    -- The tile at 3, -2 is just as good.
    assert_position(at(3, 2), record.destination)
  end)

  it("runs straight away when the engineer stands between it and its home", function()
    for _, distance in ipairs({5, 10, 16, 18, 40}) do
      local record = new_record(at(20, 0))
      flee.start_flee(record, squirrel, 1000, at(distance, 0))

      assert_position(at(-32, 0), record.flee_goal_position)
      assert_position(at(-3, 0), record.destination)
      assert_walks_to(at(-3, 0))
    end
  end)

  it("keeps running away from an engineer who stays between it and its home", function()
    local record = new_record(at(20, 0))
    for step, place in ipairs({at(-3, 0), at(-6, 0)}) do
      flee.start_flee(record, squirrel, 1000 + (step * 8), at(10, 0))
      assert_position(place, record.destination)
      squirrel.teleport(record.destination --[[@as MapPosition.struct]])
    end
  end)

  it("rests when its goal is less than one step away and the next step leads to the engineer", function()
    local record = new_record()
    record.flee_goal_position = at(3, 0)
    flee.start_flee(record, squirrel, 1000, at(20, 0))
    assert.is_nil(record.destination)
    assert_stopped()
    assert_position(at(3, 0), record.flee_goal_position)

    record.flee_goal_position = at(4, 0)
    flee.start_flee(record, squirrel, 1008, at(20, 0))
    assert_position(at(-3, 0), record.destination)
  end)

  it("runs straight away when the way home ends less than 16 tiles from the engineer", function()
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(32, 16))
    assert_position(at(32, 0), record.flee_goal_position)

    record.flee_goal_position = nil
    flee.start_flee(record, squirrel, 1000, at(24, 10))
    assert_position(at(-29.54, -12.31), record.flee_goal_position)
  end)

  it("keeps its goal until the engineer comes closer than 16 tiles to it", function()
    local record = new_record()
    flee.start_flee(record, squirrel, 1000, at(-3, 0))
    assert_position(at(32, 0), record.flee_goal_position)

    flee.start_flee(record, squirrel, 1008, at(32, 16))
    assert_position(at(32, 0), record.flee_goal_position)

    flee.start_flee(record, squirrel, 1016, at(0, -3))
    assert_position(at(32, 0), record.flee_goal_position)

    -- A step toward the old goal would still get away from the engineer here.
    flee.start_flee(record, squirrel, 1024, at(20, 6))
    assert_position(at(-30.65, -9.2), record.flee_goal_position)
  end)

  it("takes a side way when walls block the straight one", function()
    -- Each free tile is in reach of only one of the directions that the squirrel tries.
    -- The engineer stands on the other side, so that each tile is farther away from him.
    for _, tile in ipairs({{5, 3}, {4, 4}, {3, 5}, {-1, 4}}) do
      for _, side in ipairs({1, -1}) do
        clear_field()
        squirrel = surface().create_entity({name = constants.names.squirrel, position = START, force = "neutral"}) --[[@as LuaEntity]]
        wall_in({{tile[1], tile[2] * side}})

        local record = new_record(at(20, 0))
        flee.start_flee(record, squirrel, 1000, at(0, -5 * side))
        assert_position(at(tile[1], tile[2] * side), record.destination)
      end
    end
  end)

  it("takes the free tile that is nearest to its goal", function()
    wall_in({{2, 3}, {5, -3}, {3, -5}})
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(-5, 0))

    assert_position(at(5, -3), record.destination)
  end)

  it("stands still when no way is free", function()
    wall_in({})
    local record = new_record(at(20, 0))
    record.carrying = {name = "iron-plate", count = 1}
    flee.start_flee(record, squirrel, 1000, at(-3, 0))

    assert.is_nil(record.destination)
    assert_stopped()
    assert_shows_cargo(record, squirrel)
    assert.equal("flee", record.mode)
  end)

  it("does not take a step shorter than 0.9 tiles", function()
    wall_in({{1, 1}})
    local record = new_record(at(20, 20))

    -- The free tile is 1.06 tiles away, then 0.78 tiles.
    squirrel.teleport(at(0.25, 0.25))
    flee.start_flee(record, squirrel, 1000, at(-3, -3))
    assert_position(at(1, 1), record.destination)

    squirrel.teleport(at(0.45, 0.45))
    flee.start_flee(record, squirrel, 1008, at(-3, -3))
    assert.is_nil(record.destination)
  end)

  it("stands still when it has reached its goal", function()
    local record = new_record()
    record.flee_goal_position = at(0, 0)
    flee.start_flee(record, squirrel, 1000, at(-20, 0))

    assert.is_nil(record.destination)
    assert_stopped()
  end)

  it("drops what it was doing", function()
    local record = new_record(at(20, 0))
    local belt = surface().create_entity({name = "transport-belt", position = START, force = "player"})
    local target = target_ops.serialize_target(belt, "belt", "iron-plate", 1)
    record.roam_step = 4
    record.intent = "steal"
    record.target = target
    excursion.set_excursion_focus(record, target, "steal")
    belt_ops.begin_belt_ride(record, squirrel, belt, 900)
    record.feeder_nibbles_remaining = 2
    record.blocking_until_tick = 5000
    flee.start_flee(record, squirrel, 1000, at(-3, 0))

    assert.equal("flee", record.mode)
    assert.equal(5, record.roam_step)
    assert.is_nil(record.intent)
    assert.is_nil(record.target)
    assert.is_nil(record.feeder_nibbles_remaining)
    assert.is_nil(record.blocking_until_tick)
    assert.is_nil(record.belt_ride)
    assert.is_false(belt.disabled_by_script)
    assert.is_nil(record.excursion_target)
    assert.is_nil(record.excursion_intent)
  end)

  it("plans the next step after 8 ticks, or earlier when the fear ends", function()
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(-3, 0))
    assert.equal(1008, record.action_due_tick)
    assert.equal(1008, record.next_decision_tick)

    record.fear_until_tick = 1500
    flee.start_flee(record, squirrel, 1008, at(-3, 0))
    assert.equal(1016, record.action_due_tick)

    record.fear_until_tick = 1019
    flee.start_flee(record, squirrel, 1016, at(-3, 0))
    assert.equal(1019, record.action_due_tick)
    assert.equal(1019, record.next_decision_tick)
  end)

  it("flees with the entity that replaces a squirrel of another variant", function()
    squirrel.destroy()
    local sitting = surface().create_entity({name = constants.names.squirrel_sitting, position = START, force = "neutral"}) --[[@as LuaEntity]]
    local record = new_record(at(20, 0))
    record.entity = sitting
    record.carrying = {name = "iron-plate", count = 1}
    flee.start_flee(record, sitting, 1000, at(-3, 0))

    assert.is_false(sitting.valid)
    squirrel = record.entity
    assert.equal(constants.names.squirrel, squirrel.name)
    assert_position(at(4, 0), record.destination)
    assert_walks_to(at(4, 0))
    assert_shows_cargo(record, squirrel)
    storage.squirrel_entity_index[squirrel.unit_number] = nil
  end)
end)

describe("squirrels.flee end of the flight", function()
  before_each(set_up)
  after_each(clear_field)

  local tick

  -- Lets the squirrel run 1.5 tiles toward each destination, as far as it gets in 8 ticks.
  ---@param record SquirrelRecord
  ---@param engineer_position MapPosition
  ---@param ticks integer
  local function run(record, engineer_position, ticks)
    for _ = 1, ticks / 8 do
      tick = tick + 8
      flee.start_flee(record, squirrel, tick, engineer_position)
      if record.destination then
        local from, to = squirrel.position, record.destination
        local share = math.min(1, 1.5 / math.sqrt((to.x - from.x) ^ 2 + (to.y - from.y) ^ 2))
        squirrel.teleport({x = from.x + ((to.x - from.x) * share), y = from.y + ((to.y - from.y) * share)})
      end
    end
  end

  ---@param left integer
  ---@param right integer
  ---@param top integer
  ---@param bottom integer
  local function build_walls(left, right, top, bottom)
    for dx = left, right do
      for dy = top, bottom do
        surface().create_entity({name = "stone-wall", position = at(dx, dy), force = "player"})
      end
    end
  end

  ---@param record SquirrelRecord
  ---@param engineer_position MapPosition
  local function assert_rests(record, engineer_position)
    local place = squirrel.position
    for _ = 1, 30 do
      run(record, engineer_position, 8)
      assert.is_nil(record.destination)
      -- `place` is where the squirrel was before, so it cannot replace the position that it has now.
      ---@diagnostic disable-next-line: preferred-local-alias
      assert_position(place, squirrel.position)
    end
  end

  before_each(function()
    tick = 1000
  end)

  it("rests at its goal until the engineer comes closer than 16 tiles to it", function()
    for _, place in ipairs({at(-4, 0), at(-4, 0.3), at(-4.2, 0.4), at(-3.5, 1)}) do
      squirrel.teleport(place)
      local record = new_record()
      record.flee_goal_position = at(2, 0)
      run(record, at(-20, 0), 80)
      assert_rests(record, at(-20, 0))
      assert_rests(record, at(-14, 0))

      run(record, at(-13.9, 0), 8)
      assert.is_not_nil(record.destination)
    end
  end)

  it("rests in front of an obstacle that blocks its goal", function()
    build_walls(2, 8, -4, 4)
    squirrel.teleport(at(-4, 0.3))
    local record = new_record()
    record.flee_goal_position = at(6, 0)
    run(record, at(-20, 0), 320)

    assert.is_true(squirrel.position.x < at(2, 0).x)
    assert_rests(record, at(-20, 0))
  end)

  it("rests in front of an obstacle near the engineer, until the engineer comes closer", function()
    build_walls(2, 8, -8, 8)
    squirrel.teleport(at(0, 0.3))
    local record = new_record(at(20, 0))
    run(record, at(-12, 0), 320)
    assert.is_true(squirrel.position.x < at(2, 0).x)
    assert_rests(record, at(-12, 0))
    assert_rests(record, at(-13, 0))

    run(record, at(-11, 0), 8)
    assert.is_not_nil(record.destination)
  end)

  it("has almost 3 seconds for each detour that brings it no nearer to its goal", function()
    local record = new_record(at(20, 0))
    for _, place in ipairs({at(0, 0), at(2, 0)}) do
      squirrel.teleport(place)
      run(record, at(-20, 0), 8)

      for _ = 1, 22 do
        squirrel.teleport({x = place.x - 1, y = place.y + 3})
        run(record, at(-20, 0), 8)
        assert.is_not_nil(record.destination)
      end
    end
  end)
end)

describe("squirrels.flee stuck squirrel", function()
  before_each(set_up)
  after_each(clear_field)

  local function fleeing_record()
    local record = new_record(at(20, 0))
    flee.start_flee(record, squirrel, 1000, at(-3, 0))
    return record
  end

  it("is stuck after 8 ticks without progress", function()
    local record = fleeing_record()

    assert.is_false(flee.flee_is_stuck(record, squirrel, 1007))
    assert.is_true(flee.flee_is_stuck(record, squirrel, 1008))
    assert.is_true(flee.flee_is_stuck(record, squirrel, 1020))
  end)

  it("is stuck when it only moves less than 0.2 tiles", function()
    local record = fleeing_record()
    squirrel.teleport(at(0.19, 0))

    assert.is_true(flee.flee_is_stuck(record, squirrel, 1008))
  end)

  it("gets another 8 ticks after each move of 0.2 tiles", function()
    local record = fleeing_record()

    squirrel.teleport(at(0.21, 0))
    assert.is_false(flee.flee_is_stuck(record, squirrel, 1008))
    assert.is_false(flee.flee_is_stuck(record, squirrel, 1015))

    squirrel.teleport(at(0.42, 0))
    assert.is_false(flee.flee_is_stuck(record, squirrel, 1016))
    assert.is_false(flee.flee_is_stuck(record, squirrel, 1023))
    assert.is_true(flee.flee_is_stuck(record, squirrel, 1024))
  end)

  it("starts to measure when a fleeing squirrel has no last place", function()
    local record = new_record()
    record.mode = "flee"

    assert.is_false(flee.flee_is_stuck(record, squirrel, 1000))
    assert.is_false(flee.flee_is_stuck(record, squirrel, 1007))
    assert.is_true(flee.flee_is_stuck(record, squirrel, 1008))
  end)

  it("is never stuck when it does not flee or no longer exists", function()
    local record = fleeing_record()
    for _, mode in ipairs({"approach", "roam"}) do
      record.mode = mode
      assert.is_false(flee.flee_is_stuck(record, squirrel, 2000))
    end

    record.mode = "flee"
    assert.is_false(flee.flee_is_stuck(nil, squirrel, 2000))
    assert.is_false(flee.flee_is_stuck(record, nil, 2000))
    squirrel.destroy()
    assert.is_false(flee.flee_is_stuck(record, squirrel, 2000))
  end)
end)
