-- Behavioral tests for belt sitting in real game ticks: a squirrel on a belt blocks its place for items, and
-- the belt keeps moving.

local belt_theft = require("scripts.squirrels.belt_theft")
local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local field = require("tests.squirrels.field")
local flee = require("scripts.squirrels.flee")
local item_choice = require("scripts.squirrels.item_choice")
local lifecycle = require("scripts.squirrels.lifecycle")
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

  it("lets a calm squirrel take only the item in its place from a packed belt, and drop it beside the belt", function()
    local belts = place_belts(3)
    pack(belts, "iron-plate", "copper-plate")
    local record = sit_down(belts[2], "inspect", "copper-plate", 2)
    local place = position_of(record)

    assert.same({name = "copper-plate", count = 1, quality = "normal"}, record.carrying)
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
      assert.equal(1, count_on_ground("copper-plate"))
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
    ["vanishes"] = function(record)
      record.home_position = at(-40, 0)
      record.entity.destroy()
      lifecycle.remove_vanished(record)
    end
  } --[[@as table<string, fun(record: SquirrelRecord)>]]) do
    it("drops the item from its place beside the belt when a calm squirrel " .. name, function()
      local belts = place_belts(3)
      pack(belts, "iron-plate", "copper-plate")
      local record = sit_down(belts[2], "inspect", "copper-plate", 2)
      assert.is_table(record.carrying)

      leave(record)

      assert.is_nil(record.carrying)
      assert.equal(1, count_on_ground("copper-plate"))
      assert.equal(0, count_on(belts, constants.names.belt_placeholder))
    end)
  end

  it("drops a used item as it was", function()
    local belts = place_belts(3)
    pack(belts, "firearm-magazine", "firearm-magazine")
    for _, item in ipairs(belts[2].get_transport_line(1 --[[@as defines.transport_line]]).get_detailed_contents()) do
      item.stack.ammo = 3
      item.stack.health = 0.5
    end
    local record = sit_down(belts[2], "inspect", "firearm-magazine", 1)

    lifecycle.remove_killed(record, record.entity)

    local dropped = surface().find_entities_filtered({type = "item-entity", position = field.CENTER, radius = 20})
    assert.equal(1, #dropped)
    assert.equal(3, dropped[1].stack.ammo)
    assert.is_true(math.abs(dropped[1].stack.health - 0.5) < 0.01)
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

    assert.is_nil(record.carrying)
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
