-- Behavioral tests for belt sitting in real game ticks: a squirrel on a belt blocks its place for items, and
-- the belt keeps moving.

local belt_theft = require("scripts.squirrels.belt_theft")
local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local field = require("tests.squirrels.field")
local flee = require("scripts.squirrels.flee")
local item_choice = require("scripts.squirrels.item_choice")
local lifecycle = require("scripts.squirrels.lifecycle")
local math2d = require("math2d")
local target_ops = require("scripts.squirrels.target")

local at = field.at
local surface = field.surface
local EAST = defines.direction.east

describe("belt sitting", function()
  local player_position ---@type MapPosition

  -- The player is near, so that the game loop does not remove the squirrel.
  before_each(function()
    field.set_up()
    player_position = game.players[1].position
    game.players[1].teleport(at(-14, 0), surface())
  end)

  after_each(function()
    field.tear_down()
    game.players[1].teleport(player_position, surface())
  end)

  ---@param length integer
  ---@return LuaEntity[]
  local function place_belts(length)
    local belts = {} ---@type LuaEntity[]
    for index = 1, length do
      belts[index] = surface().create_entity({
        name = "transport-belt", position = at(index - 1, 0), direction = EAST, force = "player"
      }) --[[@as LuaEntity]]
    end
    return belts
  end

  -- Fills every place. The items at the end of the last belt cannot move, so the whole belt stands still.
  ---@param belts LuaEntity[]
  ---@param left string
  ---@param right string
  local function pack(belts, left, right)
    for _, belt in ipairs(belts) do
      for line_index, name in ipairs({left, right}) do
        for place = 0, 3 do
          assert.is_true(belt.get_transport_line(line_index --[[@as defines.transport_line]]).insert_at(place * 0.25, {name = name, count = 1}))
        end
      end
    end
  end

  ---@param belts LuaEntity[]
  ---@param name string
  ---@return integer
  local function count_on(belts, name)
    local count = 0
    for _, belt in ipairs(belts) do
      for line_index = 1, 2 do
        count = count + belt.get_transport_line(line_index --[[@as defines.transport_line]]).get_item_count(name)
      end
    end
    return count
  end

  ---@param name string
  ---@return integer
  local function count_on_ground(name)
    local count = 0
    for _, item in ipairs(surface().find_entities_filtered({type = "item-entity", position = field.CENTER, radius = 20})) do
      if item.stack.name == name then
        count = count + item.stack.count
      end
    end
    return count
  end

  ---@param belt LuaEntity?
  ---@param line_index integer
  ---@param place MapPosition
  ---@return string? item_name
  local function item_at(belt, line_index, place)
    ---@cast belt -?
    local line = belt.get_transport_line(line_index --[[@as defines.transport_line]])
    for _, item in ipairs(line.get_detailed_contents()) do
      if math2d.position.distance(line.get_line_item_position(item.position), place) < 0.05 then
        return item.stack.name
      end
    end
    return nil
  end

  ---@param belt LuaEntity?
  ---@param intent SquirrelIntent
  ---@param item_name string?
  ---@param line_index integer?
  ---@return SquirrelRecord
  local function sit_down(belt, intent, item_name, line_index)
    ---@cast belt -?
    local record = field.spawn_squirrel(at(0, 3), at(-6, 0))
    record.intent = intent
    record.last_action_tick = -100000
    record.target = target_ops.serialize_target(belt, "belt", item_name, 1)
    record.target.line_index = line_index or 1
    belt_theft.start_belt_block(record, record.entity, belt, game.tick)
    return record
  end

  ---@param record SquirrelRecord
  ---@return MapPosition.struct
  local function position_of(record)
    return record.entity.position --[[@as MapPosition.struct]]
  end

  ---@param record SquirrelRecord
  ---@return boolean
  local function can_put_item_under(record)
    local ride = record.belt_ride --[[@as BeltRide]]
    local line = ride.belt.entity.get_transport_line(ride.line_index --[[@as defines.transport_line]])
    return line.can_insert_at(ride.remaining)
  end

  it("lets nothing put an item where the squirrel sits, while the squirrel moves with the belt", function()
    local belts = place_belts(6)
    local record = sit_down(belts[1], "inspect")
    local start_x = position_of(record).x

    async(120)
    on_tick(function()
      assert.is_false(can_put_item_under(record))
      if position_of(record).x > start_x + 3 then
        done()
      end
    end)
  end)

  it("lets a circuit network count the squirrels on a belt", function()
    local belts = place_belts(6)
    local wired_belt = belts[1] --[[@as LuaEntity]]
    local combinator = field.place("constant-combinator", at(1, 3))
    local red = defines.wire_connector_id.circuit_red
    local belt_connector = wired_belt.get_wire_connector(red, true) --[[@as LuaWireConnector]]
    assert.is_true(belt_connector.connect_to(combinator.get_wire_connector(red, true) --[[@as LuaWireConnector]]))
    local behavior = wired_belt.get_or_create_control_behavior() --[[@as LuaTransportBeltControlBehavior]]
    behavior.read_contents = true
    behavior.read_contents_mode = defines.control_behavior.transport_belt.content_read_mode.entire_belt_hold
    sit_down(belts[1], "inspect", nil, 1)
    sit_down(belts[1], "inspect", nil, 2)

    async(60)
    after_ticks(10, function()
      assert.equal(2, combinator.get_signal({type = "item", name = constants.names.belt_placeholder}, red))
      done()
    end)
  end)

  it("lets no inserter put an item where the squirrel sits", function()
    -- The belts form a ring, so the place of the squirrel passes the inserter again and again. It is the only place
    -- without an item.
    local ring = {} ---@type LuaEntity[]
    for index, part in ipairs({{0, 0, "east"}, {1, 0, "south"}, {1, 1, "west"}, {0, 1, "north"}}) do
      ring[index] = surface().create_entity({
        name = "transport-belt", position = at(part[1], part[2]), direction = defines.direction[part[3]], force = "player"
      }) --[[@as LuaEntity]]
    end
    for _, belt in ipairs(ring) do
      for line_index = 1, 2 do
        local line = belt.get_transport_line(line_index --[[@as defines.transport_line]])
        for step = 0, math.floor(line.line_length / 0.01) do
          line.insert_at(step * 0.01, {name = "iron-plate", count = 1})
        end
      end
    end
    local chest = field.place("wooden-chest", at(0, -2))
    chest.insert({name = "coal", count = 50})
    local inserter = surface().create_entity({
      name = "burner-inserter", position = at(0, -1), direction = defines.direction.north, force = "player"
    }) --[[@as LuaEntity]]
    inserter.get_fuel_inventory().insert({name = "coal", count = 5})
    local records = {sit_down(ring[1], "inspect", nil, 1), sit_down(ring[1], "inspect", nil, 2)}
    for _, record in ipairs(records) do
      assert.is_table(record.belt_ride.item)
      record.blocking_until_tick = game.tick + 10000
      record.action_due_tick = game.tick + 10000
    end

    async(700)
    after_ticks(300, function()
      assert.is_true(inserter.held_stack.valid_for_read, "the inserter holds nothing")
      assert.equal(0, count_on(ring, "coal"))
      -- Without the squirrels and their items, the inserter finds the places.
      for _, record in ipairs(records) do
        record.belt_ride.item = nil
        lifecycle.discard(record)
      end
      after_ticks(200, function()
        assert.is_true(count_on(ring, "coal") > 0)
        done()
      end)
    end)
  end)

  it("does not stop the items on the belt", function()
    local belts = place_belts(6)
    assert.is_true(belts[1].get_transport_line(1 --[[@as defines.transport_line]]).insert_at_back({name = "iron-plate", count = 1}))
    sit_down(belts[1], "inspect", nil, 2)

    async(240)
    after_ticks(220, function()
      assert.equal(1, count_on({belts[6]}, "iron-plate"))
      done()
    end)
  end)

  it("prefers a free place, so a calm squirrel takes nothing", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "copper-plate")
    belts[2].get_transport_line(2 --[[@as defines.transport_line]]).clear()

    local record = sit_down(belts[2], "inspect", "iron-plate", 1)

    assert.equal(2, record.belt_ride.line_index)
    assert.is_nil(record.carrying)
    assert.is_false(can_put_item_under(record))
  end)

  it("lets a calm squirrel take only the item in its place from a packed belt, and put it back", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "copper-plate")
    local record = sit_down(belts[2], "inspect", "copper-plate", 2)
    local place = position_of(record)

    assert.same({name = "copper-plate", count = 1, quality = "normal"}, record.belt_ride.item)
    assert.is_nil(record.carrying)
    assert.equal(11, count_on(belts, "copper-plate"))
    assert.equal(12, count_on(belts, "iron-plate"))
    assert.is_true(cooldowns.theft_is_available(record, game.tick))
    assert.is_nil(record.last_loot_name)

    async(400)
    after_ticks(60, function()
      -- The belt is backed up, so the squirrel stays where it is, like the items.
      assert.same(place, position_of(record))
      assert.is_false(can_put_item_under(record))
    end)
    on_tick(function()
      if record.belt_ride then
        return
      end
      assert.equal("roam", record.mode)
      assert.is_nil(record.carrying)
      assert.equal(12, count_on(belts, "copper-plate"))
      assert.equal("copper-plate", item_at(belts[2], 2, place))
      assert.equal(0, count_on_ground("copper-plate"))
      assert.equal(0, table_size(surface().find_entities_filtered({name = "forest-stash", position = field.CENTER, radius = 60})))
      done()
    end)
  end)

  for name, leave in pairs({
    ["flees"] = function(record)
      flee.start_flee(record, record.entity, game.tick, at(0, 8))
      assert.equal("flee", record.mode)
    end,
    ["is put away because no player is near"] = function(record)
      lifecycle.put_away(record, record.entity)
    end,
    ["is killed"] = function(record)
      lifecycle.remove_killed(record, record.entity)
    end,
    ["is removed by a debug command"] = function(record)
      lifecycle.discard(record)
    end,
    ["vanishes"] = function(record)
      record.home_position = at(-40, 0)
      record.entity.destroy()
      lifecycle.remove_vanished(record)
    end
  } --[[@as table<string, fun(record: SquirrelRecord)>]]) do
    it("puts the item back into its place when a calm squirrel " .. name, function()
      local belts = place_belts(3)
      pack(belts, "iron-plate", "copper-plate")
      local record = sit_down(belts[2], "inspect", "copper-plate", 2)
      local place = record.belt_ride.position
      assert.equal(constants.names.belt_placeholder, item_at(belts[2], 2, place))

      leave(record)

      assert.is_nil(record.carrying)
      assert.equal("copper-plate", item_at(belts[2], 2, place))
      assert.equal(12, count_on(belts, "copper-plate"))
      assert.equal(0, count_on_ground("copper-plate"))
      assert.equal(0, count_on(belts, constants.names.belt_placeholder))
    end)
  end

  it("puts the item back at the end of the belts, when the belts move again", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "copper-plate")
    local record = sit_down(belts[2], "inspect", "copper-plate", 2)
    assert.is_table(record.belt_ride.item)
    belts[3].get_transport_line(2 --[[@as defines.transport_line]]).clear()

    async(200)
    -- The test takes the plates away at the end of the belts, so that the squirrel gets there.
    on_tick(function()
      if record.belt_ride and record.belt_ride.item then
        local first = belts[3].get_transport_line(2 --[[@as defines.transport_line]]).get_detailed_contents()[1]
        if first and first.position < 0.01 and first.stack.name == "copper-plate" then
          first.stack.clear()
        end
        return
      end
      assert.equal("copper-plate", belts[3].get_transport_line(2 --[[@as defines.transport_line]]).get_detailed_contents()[1].stack.name)
      assert.equal(0, count_on_ground("copper-plate"))
      assert.equal(0, count_on(belts, constants.names.belt_placeholder))
      done()
    end)
  end)

  it("drops the item beside the belt when its place is gone", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "copper-plate")
    local record = sit_down(belts[2], "inspect", "copper-plate", 2)
    for _, belt in ipairs(belts) do
      belt.destroy()
    end

    lifecycle.put_away(record, record.entity)

    assert.equal(1, count_on_ground("copper-plate"))
  end)

  it("puts a used item back as it was", function()
    local belts = place_belts(3)
    pack(belts, "firearm-magazine", "firearm-magazine")
    local line = belts[2].get_transport_line(1 --[[@as defines.transport_line]])
    for _, item in ipairs(line.get_detailed_contents()) do
      item.stack.ammo = 3
      item.stack.health = 0.5
    end
    local record = sit_down(belts[2], "inspect", "firearm-magazine", 1)
    assert.equal(3, line.get_item_count("firearm-magazine"))

    lifecycle.remove_killed(record, record.entity)

    assert.equal(4, line.get_item_count("firearm-magazine"))
    for _, item in ipairs(line.get_detailed_contents()) do
      assert.equal(3, item.stack.ammo)
      assert.is_true(math.abs(item.stack.health - 0.5) < 0.01)
    end
  end)

  it("leaves an item with extra data on the belt, and then blocks nothing", function()
    local belts = place_belts(3)
    pack(belts, "modular-armor", "modular-armor")
    for line_index = 1, 2 do
      for _, item in ipairs(belts[2].get_transport_line(line_index --[[@as defines.transport_line]]).get_detailed_contents()) do
        assert.is_not_nil(item.stack.item)
      end
    end

    local record = sit_down(belts[2], "inspect", "modular-armor", 1)

    assert.is_nil(record.belt_ride.item)
    assert.is_nil(record.belt_ride.placeholder_id)
    assert.equal(24, count_on(belts, "modular-armor"))
  end)

  for name, next_belt in pairs({
    ["a tunnel"] = {name = "underground-belt", type = "input", dx = 1},
    ["a loader"] = {name = "loader", type = "input", dx = 1.5}
  }) do
    it("lets a thief take an item at the end of a belt before " .. name .. " without a placeholder", function()
      local belts = place_belts(1)
      surface().create_entity({
        name = next_belt.name, type = next_belt.type, position = at(next_belt.dx, 0), direction = EAST, force = "player"
      })
      belts[1].get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0, {name = "iron-plate", count = 1})

      local record = sit_down(belts[1], "steal", "iron-plate", 1)

      assert.equal("iron-plate", record.carrying.name)
      assert.is_nil(record.belt_ride.placeholder_id)
      assert.equal(belts[1], record.belt_ride.belt.entity)
      assert.equal(0, count_on(belts, constants.names.belt_placeholder))
    end)
  end

  it("does not let a squirrel want the place of another squirrel", function()
    local belts = place_belts(1)
    sit_down(belts[1], "inspect")

    assert.is_nil(item_choice.choose_belt_item(belts[1] --[[@as LuaEntity]]))
  end)

  it("lets a thief sit down on the item that it wants", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "iron-plate")
    local line = belts[1].get_transport_line(2 --[[@as defines.transport_line]])
    line.get_detailed_contents()[3].stack.set_stack({name = "copper-plate", count = 1})
    local item_place = line.get_line_item_position(line.get_detailed_contents()[3].position)

    local record = sit_down(belts[1], "steal", "copper-plate", 2)

    assert.same({name = "copper-plate", count = 1, quality = "normal"}, record.carrying)
    assert.equal(0, count_on(belts, "copper-plate"))
    assert.equal(23, count_on(belts, "iron-plate"))
    assert.same(item_place, record.entity.position)
    assert.is_false(can_put_item_under(record))
    assert.is_false(cooldowns.theft_is_available(record, game.tick))
  end)

  it("lets a thief without a place stay for the next grab when its item comes by", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "iron-plate")
    local record = sit_down(belts[2], "steal", "copper-plate", 1)
    assert.is_nil(record.belt_ride.placeholder_id)
    for _, item in ipairs(belts[2].get_transport_line(1 --[[@as defines.transport_line]]).get_detailed_contents()) do
      item.stack.set_stack({name = "copper-plate", count = 1})
    end
    belts[2].get_transport_line(2 --[[@as defines.transport_line]]).get_detailed_contents()[1].stack.set_stack({name = "copper-plate", count = 1})

    belt_theft.perform_belt_theft(record, record.entity, game.tick)

    assert.equal("copper-plate", record.carrying.name)
    assert.is_true(count_on(belts, "copper-plate") > 0)
    assert.equal("blocking", record.mode)
    assert.is_true(record.action_due_tick > game.tick)
  end)

  it("hops off at the end of the belt at once", function()
    local belts = place_belts(2)
    local record = sit_down(belts[1], "inspect")

    async(120)
    on_tick(function()
      if not record.belt_ride then
        assert.equal("roam", record.mode)
        assert.is_true(record.entity.position.x > at(1, 0).x)
        done()
      end
    end)
  end)
end)
