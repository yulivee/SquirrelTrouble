-- Behavioral tests for scripts/squirrels/placeholder.lua: the placeholder stays under its squirrel, whatever takes it
-- from the belt, and nobody keeps it.

local belt_ops = require("scripts.squirrels.belt")
local belt_theft = require("scripts.squirrels.belt_theft")
local constants = require("scripts.constants")
local field = require("tests.squirrels.field")
local placeholder = require("scripts.squirrels.placeholder")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")

local at = field.at
local surface = field.surface

describe("squirrels.placeholder", function()
  local player_position ---@type MapPosition
  local take_back = placeholder.take_back

  before_each(function()
    field.set_up()
    player_position = game.players[1].position
    game.players[1].teleport(at(-14, 0), surface())
  end)

  after_each(function()
    placeholder.take_back = take_back
    field.tear_down()
    game.players[1].teleport(player_position, surface())
  end)

  ---@return LuaTransportLine
  local function place_line()
    local belt = surface().create_entity({
      name = "transport-belt", position = at(0, 0), direction = defines.direction.east, force = "player"
    }) --[[@as LuaEntity]]
    return belt.get_transport_line(1 --[[@as defines.transport_line]])
  end

  ---@param line LuaTransportLine
  ---@return integer
  local function count_on(line)
    return line.get_item_count(constants.names.belt_placeholder)
  end

  ---@param belt LuaEntity
  ---@return integer
  local function placeholder_count(belt)
    return squirrels.debug_blocked_place_count(surface().index, belt.position)
  end

  ---@param belt LuaEntity
  ---@return SquirrelRecord
  local function sit_down(belt)
    local record = field.spawn_squirrel(at(0, 3), at(-6, 0))
    record.target = target_ops.serialize_target(belt, "belt", nil, 1)
    record.intent = "inspect"
    belt_theft.start_belt_block(record, record.entity, belt, game.tick)
    return record
  end

  it("returns the new placeholder, not of one that lies there already", function()
    local line = place_line()
    local _, far = placeholder.put(line, 0.8)
    local _, near = placeholder.put(line, 0.3)
    local far_id, near_id = far.unique_id, near.unique_id

    assert.are_not.equal(far_id, near_id)
    assert.is_true(math.abs(far.position - 0.8) < 0.05 and math.abs(near.position - 0.3) < 0.05)
    assert.equal(near_id, placeholder.find_on_line(line, near_id).unique_id)
    assert.is_nil(placeholder.find_on_line(line, near_id + far_id))
  end)

  it("is found on the next belt when the game moves it there", function()
    local line = place_line()
    local next_belts = {} ---@type LuaEntity[]
    for index = 1, 4 do
      next_belts[index] = surface().create_entity({
        name = "transport-belt", position = at(index, 0), direction = defines.direction.east, force = "player"
      }) --[[@as LuaEntity]]
    end

    -- The game joins the lines of the belts after about 90 ticks.
    async(130)
    after_ticks(120, function()
      local found_line, item = placeholder.put(line, 0)

      assert.equal(next_belts[1], found_line.owner)
      assert.equal(constants.names.belt_placeholder, item.stack.name)
      done()
    end)
  end)

  it("fits between items that moved up in the meantime", function()
    local line = place_line()
    for place = 0, 3 do
      assert.is_true(line.insert_at(place * 0.25, {name = "iron-plate", count = 1}))
    end

    placeholder.put(line, 0.25)

    assert.equal(1, count_on(line))
    assert.equal(4, line.get_item_count("iron-plate"))
  end)

  it("is found and removed on a line beside the last place, but only the one with the id", function()
    local line = place_line()
    local _, put_item = placeholder.put(line, 0.8)
    local _, other_item = placeholder.put(line, 0.3)
    local id, other_id = put_item.unique_id, other_item.unique_id
    local found_line, item = placeholder.find_near(surface(), at(1, 0), id)
    assert.equal(line.owner, found_line.owner)
    assert.equal(id, item.unique_id)

    placeholder.remove(surface(), at(1, 0), id)

    assert.equal(1, count_on(line))
    assert.is_table(placeholder.find_on_line(line, other_id))
  end)

  it("goes back from the inventory of a player to the belt under the squirrel", function()
    local line = place_line()
    local record = sit_down(line.owner)
    line.clear()
    local player = game.players[1]
    player.insert({name = constants.names.belt_placeholder, count = 1})
    player.insert({name = "iron-plate", count = 1})

    belt_ops.advance_belt_ride(record, record.entity, game.tick)

    assert.equal(0, player.get_item_count(constants.names.belt_placeholder))
    assert.equal(1, player.remove_item({name = "iron-plate", count = 1}))
    assert.equal(1, count_on(line))
  end)

  for name, stopped in pairs({["a moving belt"] = false, ["a backed-up belt"] = true}) do
    it("does not leave " .. name .. " when an inserter grabs it", function()
      local belts = {} ---@type LuaEntity[]
      for index = 1, 6 do
        belts[index] = surface().create_entity({
          name = "transport-belt", position = at(index - 1, 0), direction = defines.direction.east, force = "player"
        }) --[[@as LuaEntity]]
        for line_index = 1, stopped and 2 or 0 do
          for place = 0, 3 do
            belts[index].get_transport_line(line_index --[[@as defines.transport_line]]).insert_at(place * 0.25, {name = "iron-plate", count = 1})
          end
        end
      end
      local inserter = surface().create_entity({
        name = "burner-inserter", position = at(2, 1), direction = defines.direction.north, force = "player"
      }) --[[@as LuaEntity]]
      inserter.get_fuel_inventory().insert({name = "coal", count = 5})
      local chest = field.place("wooden-chest", at(2, 2))
      local record = sit_down(belts[stopped and 3 or 1] --[[@as LuaEntity]])

      local grabs = 0
      ---@param search_surface LuaSurface
      ---@param position MapPosition
      placeholder.take_back = function(search_surface, position)
        local hand = inserter.held_stack
        grabs = grabs + (hand.valid_for_read and hand.name == constants.names.belt_placeholder and 1 or 0)
        take_back(search_surface, position)
      end

      async(constants.squirrel_belt_inspect_duration + 120)
      on_tick(function()
        if record.belt_ride then
          return
        end
        assert.is_true(stopped or grabs > 0, "the inserter never grabbed it")
        assert.equal(stopped, chest.get_item_count("iron-plate") > 0)
        assert.equal(0, chest.get_item_count(constants.names.belt_placeholder))
        assert.is_false(inserter.held_stack.valid_for_read and inserter.held_stack.name == constants.names.belt_placeholder)
        for _, belt in ipairs(belts) do
          assert.equal(0, placeholder_count(belt))
        end
        done()
      end)
    end)
  end

  it("does not go to a player who mines the belt", function()
    local line = place_line()
    line.insert_at(0.3, {name = "iron-plate", count = 1})
    local belt = line.owner
    sit_down(belt)
    local player = game.players[1]
    player.teleport(at(-3, 0), surface())

    assert.is_true(player.mine_entity(belt, true))

    assert.equal(0, player.get_item_count(constants.names.belt_placeholder))
    assert.equal(1, player.remove_item({name = "iron-plate", count = 1}))
    player.remove_item({name = "transport-belt", count = 1})
  end)

  for _, half in ipairs({"left", "right"}) do
    it("rides to the " .. half .. " half of a splitter that sorts squirrels to it", function()
      local belts = {} ---@type table<string, LuaEntity>
      for name, part in pairs({start = {0, 0}, left = {2, 0}, right = {2, 1}}) do
        belts[name] = surface().create_entity({
          name = "transport-belt", position = at(part[1], part[2]), direction = defines.direction.east, force = "player"
        }) --[[@as LuaEntity]]
      end
      local splitter = surface().create_entity({
        name = "splitter", position = at(1, 0.5), direction = defines.direction.east, force = "player"
      }) --[[@as LuaEntity]]
      splitter.splitter_filter = {name = constants.names.belt_placeholder}
      splitter.splitter_output_priority = half
      local record = sit_down(belts.start --[[@as LuaEntity]])

      async(200)
      on_tick(function()
        local belt = record.belt_ride.belt.entity
        if belt == belts.start or belt == splitter then
          return
        end
        assert.equal(belts[half], belt)
        done()
      end)
    end)
  end

  for mode, grabs_squirrel in pairs({whitelist = true, blacklist = false}) do
    it("never reaches the chest of an inserter with a " .. mode .. " of squirrels", function()
      local belt = place_line().owner
      -- The belt is full, so the squirrel stays in front of the inserter.
      for slot = 0, 3 do
        belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(slot * 0.25, {name = "coal", count = 1})
      end
      local chest = field.place("steel-chest", at(0, 2))
      local inserter = surface().create_entity({
        name = "burner-inserter", position = at(0, 1), direction = defines.direction.north, force = "player"
      }) --[[@as LuaEntity]]
      inserter.get_fuel_inventory().insert({name = "coal", count = 5})
      inserter.use_filters = true
      inserter.inserter_filter_mode = mode
      inserter.set_filter(1, {name = constants.names.belt_placeholder})
      local record = sit_down(belt)
      record.blocking_until_tick = game.tick + 10000
      record.action_due_tick = game.tick + 10000
      local first_id = record.belt_ride.placeholder_id
      local was_grabbed = false

      async(400)
      on_tick(function()
        -- After each grab, the squirrel gets a new placeholder. It has none at the end of the belt.
        local ride = record.belt_ride
        was_grabbed = was_grabbed or ride ~= nil and ride.placeholder_id ~= nil and ride.placeholder_id ~= first_id
      end)
      after_ticks(300, function()
        assert.equal(grabs_squirrel, was_grabbed)
        assert.equal(not grabs_squirrel, chest.get_item_count("coal") > 0)
        assert.equal(0, chest.get_item_count(constants.names.belt_placeholder))
        done()
      end)
    end)
  end

  it("does not go to the robots that mine the belts", function()
    -- The belts form a ring, so only the robots end the ride.
    local belts = {} ---@type LuaEntity[]
    for index, part in ipairs({{0, 0, "east"}, {1, 0, "south"}, {1, 1, "west"}, {0, 1, "north"}}) do
      belts[index] = surface().create_entity({
        name = "transport-belt", position = at(part[1], part[2]), direction = defines.direction[part[3]], force = "player"
      }) --[[@as LuaEntity]]
    end
    local record = sit_down(belts[1] --[[@as LuaEntity]])
    record.blocking_until_tick = game.tick + 10000
    record.action_due_tick = game.tick + 10000
    field.place("electric-energy-interface", at(8, 8))
    field.place("substation", at(5, 8))
    local roboport = field.place("roboport", at(0, 7))
    roboport.insert({name = "construction-robot", count = 2})
    local chest = field.place("storage-chest", at(4, 4))

    async(60 * 30)
    -- The roboport needs some power first.
    after_ticks(60, function()
      assert.is_number(record.belt_ride.placeholder_id)
      for _, belt in ipairs(belts) do
        assert.is_true(belt.order_deconstruction("player"))
      end
    end)
    on_tick(function()
      if chest.get_item_count("transport-belt") < #belts then
        return
      end
      assert.is_nil(record.belt_ride)
      assert.equal(0, chest.get_item_count(constants.names.belt_placeholder))
      assert.equal(0, roboport.get_item_count(constants.names.belt_placeholder))
      done()
    end)
  end)
end)
