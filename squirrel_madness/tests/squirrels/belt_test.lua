-- Behavioral tests for scripts/squirrels/belt.lua. Exercises the
-- belt mechanics against a live transport
-- belt and rider entity plus real storage. The tests of the placeholder are in placeholder_test.lua.

local constants = require("scripts.constants")
local belt = require("scripts.squirrels.belt")
local belt_theft = require("scripts.squirrels.belt_theft")
local math2d = require("math2d")
local position_util = require("scripts.util.position")
local scene = require("tests.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")

local BELT_POS = {x = 220, y = 220}
local surface = scene.surface

describe("squirrels.belt submodule", function()
  local belt_entity ---@type LuaEntity
  local rider ---@type LuaEntity

  ---@param name string
  ---@param position MapPosition
  ---@param type "input"|"output"?
  ---@return LuaEntity
  local function place_eastward(name, position, type)
    return surface().create_entity({
      name = name, position = position, direction = defines.direction.east, type = type, force = "player"
    }) --[[@as LuaEntity]]
  end

  ---@return LuaEntity
  local function create_rider()
    return surface().create_entity({name = constants.names.squirrel, position = BELT_POS, force = "neutral"}) --[[@as LuaEntity]]
  end

  before_each(function()
    scene.set_up(BELT_POS)
    belt_entity = place_eastward("transport-belt", BELT_POS)
    rider = create_rider()
  end)

  after_each(scene.tear_down)

  -- A squirrel that sits in a free place of the belt.
  ---@param squirrel_id integer
  ---@param entity LuaEntity
  ---@param belt_under_squirrel LuaEntity
  ---@param line_index integer?
  ---@return SquirrelRecord
  local function sit(squirrel_id, entity, belt_under_squirrel, line_index)
    local record = ({
      squirrel_id = squirrel_id, surface_index = surface().index, entity = entity, mode = "blocking",
      target = {target_type = "belt", line_index = line_index or 1}
    }) --[[@as SquirrelRecord]]
    storage.squirrels[squirrel_id] = record
    belt.begin_belt_ride(record, entity, belt_under_squirrel, belt.free_place(belt_under_squirrel, line_index or 1))
    return record
  end

  ---@param belt_with_items LuaEntity
  ---@return integer
  local function placeholder_count(belt_with_items)
    return squirrels.debug_blocked_place_count(surface().index, belt_with_items.position)
  end

  it("begins a belt ride: blocks a place, registers the rider, records the ride", function()
    local record = sit(1, rider, belt_entity, 2)

    assert.equal(belt_entity, record.belt_ride.belt.entity)
    assert.equal(2, record.belt_ride.line_index)
    assert.equal(1, belt_entity.get_transport_line(2 --[[@as defines.transport_line]]).get_item_count(constants.names.belt_placeholder))
    assert.same({[1] = true}, storage.squirrel_active_belt_riders)
    assert.equal("belt", record.target.target_type)
    assert.same(record.belt_ride.position, rider.position)
  end)

  it("clears a belt ride: frees the place and deregisters the rider", function()
    local record = sit(1, rider, belt_entity)

    belt.clear_belt_ride(record)

    assert.is_nil(record.belt_ride)
    assert.same({}, storage.squirrel_active_belt_riders)
    assert.equal(0, placeholder_count(belt_entity))
  end)

  it("blocks nothing when it gets no place, and waits where it sits", function()
    local record = sit(1, rider, belt_entity)
    belt.begin_belt_ride(record, rider, belt_entity, nil)
    local place = record.belt_ride.position
    rider.teleport({x = BELT_POS.x + 3, y = BELT_POS.y})

    belt.advance_belt_ride(record, rider, 100)

    assert.equal(0, placeholder_count(belt_entity))
    assert.same(place, rider.position)
    assert.is_table(record.belt_ride)
  end)

  it("finds the free place that is the farthest from the end, and none on a full belt", function()
    local far = belt.free_place(belt_entity, 1) --[[@as BeltPlace]]
    assert.equal(1, far.line.index)
    assert.is_true(math.abs(far.remaining - 0.85) < 0.001)

    local filled = place_eastward("transport-belt", {x = BELT_POS.x, y = BELT_POS.y + 2})
    place_eastward("transport-belt", {x = BELT_POS.x - 1, y = BELT_POS.y + 2})
    for line_index = 1, 2 do
      for slot = 0, 4 do
        filled.get_transport_line(line_index --[[@as defines.transport_line]]).insert_at(slot * 0.25, {name = "iron-plate", count = 1})
      end
    end
    assert.is_nil(belt.free_place(filled, 1))
  end)

  it("finds the wanted item that is the farthest from the end, but not the place of another squirrel", function()
    sit(1, rider, belt_entity)
    local line = belt_entity.get_transport_line(1 --[[@as defines.transport_line]])
    line.insert_at(0, {name = "coal", count = 1})
    line.insert_at(0.3, {name = "coal", count = 1})

    ---@param name string
    ---@return BeltPlace?
    local function find(name)
      return belt.item_place(belt_entity, 2, function(stack) return stack.name == name end)
    end

    assert.is_true(math.abs(find("coal").remaining - 0.3) < 0.05)
    assert.equal("coal", find("coal").stack.name)
    assert.is_nil(find("iron-plate"))
    assert.is_nil(find(constants.names.belt_placeholder))
  end)

  it("removes items from a belt transport line", function()
    local line = belt_entity.get_transport_line(defines.transport_line.left_line)
    line.insert_at_back({name = constants.names.nut, count = 1})

    local removed = belt.remove_belt_item(belt_entity, constants.names.nut, 1)

    assert.is_true(removed >= 1)
  end)

  it("takes the item that it looks for, not another item that comes first", function()
    local left = belt_entity.get_transport_line(defines.transport_line.left_line)
    local right = belt_entity.get_transport_line(defines.transport_line.right_line)
    left.insert_at_back({name = "coal", count = 1})
    right.insert_at_back({name = "iron-plate", count = 1})

    assert.equal(1, belt.remove_belt_item(belt_entity, "iron-plate", 1))

    assert.equal(1, left.get_item_count("coal"))
    assert.equal(0, right.get_item_count("iron-plate"))
  end)

  it("does not move a squirrel without a ride", function()
    local record = sit(1, rider, belt_entity)
    belt.clear_belt_ride(record)
    assert.is_true(rider.teleport(BELT_POS))

    belt.advance_belt_ride(record, rider, 110)

    assert.same(BELT_POS, rider.position)
  end)

  for name, change in pairs({
    ["roams"] = function(record) record.mode = "roam" end,
    ["walks to a target"] = function(record) record.mode = "approach" end,
    ["wants a chest"] = function(record) record.target.target_type = "chest" end,
    ["is gone"] = function(record) record.entity.destroy() end
  } --[[@as table<string, fun(record: SquirrelRecord)>]]) do
    it("ends the ride when the squirrel " .. name, function()
      local record = sit(1, rider, belt_entity)
      belt.advance_active_belt_riders(105)
      assert.is_not_nil(record.belt_ride)

      change(record)
      belt.advance_active_belt_riders(110)

      assert.is_nil(record.belt_ride)
      assert.same({}, storage.squirrel_active_belt_riders)
      assert.equal(0, placeholder_count(belt_entity))
    end)
  end

  it("ends the ride when the belt is gone", function()
    local record = sit(1, rider, belt_entity)
    belt_entity.destroy()

    belt.advance_belt_ride(record, rider, 110)

    assert.is_nil(record.belt_ride)
    assert.same({}, storage.squirrel_active_belt_riders)
  end)

  it("blocks its place again on a new belt on the same tile", function()
    local record = sit(1, rider, belt_entity)
    belt_entity.destroy()
    local new_belt = place_eastward("transport-belt", BELT_POS)

    belt.advance_belt_ride(record, rider, 110)

    assert.equal(new_belt, record.belt_ride.belt.entity)
    assert.equal(1, placeholder_count(new_belt))
  end)

  it("keeps its only place on a belt that is upgraded", function()
    local record = sit(1, rider, belt_entity, 2)
    local place_before = position_util.clone(record.belt_ride.position)
    local fast_belt = surface().create_entity({
      name = "fast-transport-belt", position = BELT_POS, direction = defines.direction.east, force = "player",
      fast_replace = true, spill = false
    }) --[[@as LuaEntity]]
    assert.is_false(belt_entity.valid)

    belt.advance_belt_ride(record, rider, 110)

    assert.equal(1, placeholder_count(fast_belt))
    assert.equal(fast_belt, record.belt_ride.belt.entity)
    assert.same(place_before, record.belt_ride.position)
    belt.clear_belt_ride(record)
    assert.equal(0, placeholder_count(fast_belt))
  end)

  it("gives each of two squirrels its own place, and frees only the place of the one that leaves", function()
    local first = sit(1, rider, belt_entity)
    local second = sit(2, create_rider(), belt_entity)
    assert.equal(2, placeholder_count(belt_entity))
    assert.are_not.same(first.belt_ride.position, second.belt_ride.position)

    belt.clear_belt_ride(first)

    assert.equal(1, placeholder_count(belt_entity))
    local place_before = position_util.clone(second.belt_ride.position)
    belt.advance_belt_ride(second, second.entity, 110)
    assert.same(place_before, second.belt_ride.position)
    assert.equal(1, placeholder_count(belt_entity))
  end)

  it("sits down on each line of a splitter", function()
    belt_entity.destroy()
    local splitter = place_eastward("splitter", BELT_POS)
    for line_index = 1, 8 do
      local record = sit(1, rider, splitter, line_index)
      assert.equal(line_index, record.belt_ride.line_index)
      belt.clear_belt_ride(record)
    end
  end)

  -- A squirrel blocks its place at the end of a line only when the line leads to a belt where it can ride on.
  ---@param belt_under_squirrel LuaEntity
  ---@param line_index integer
  ---@return boolean
  local function rides_on_from_end(belt_under_squirrel, line_index)
    local record = ({squirrel_id = 1, surface_index = surface().index, entity = rider, mode = "blocking"}) --[[@as SquirrelRecord]]
    local line = belt_under_squirrel.get_transport_line(line_index --[[@as defines.transport_line]])
    belt.begin_belt_ride(record, rider, belt_under_squirrel, {line = line, remaining = 0.05})
    local rides_on = record.belt_ride.placeholder_id ~= nil
    belt.clear_belt_ride(record)
    return rides_on
  end

  it("rides on from the back of a splitter to its front, and hops off there when nothing follows", function()
    belt_entity.destroy()
    local splitter = place_eastward("splitter", {x = BELT_POS.x, y = BELT_POS.y + 0.5})

    for line_index = 1, 8 do
      assert.equal(line_index <= 4, rides_on_from_end(splitter, line_index), "line " .. line_index)
    end
  end)

  -- The upper half of the splitter leads into the side of one belt, and the lower half into the side of another one.
  -- Only one of them is a tunnel, so the squirrel must know which of the two belts its line leads to.
  local NORTH, SOUTH = defines.direction.north, defines.direction.south
  for _, tunnel_half in ipairs({"upper", "lower"}) do
    for direction_name, direction in pairs({north = NORTH, south = SOUTH}) do
      for tunnel_direction_name, tunnel_direction in pairs({north = NORTH, south = SOUTH}) do
        local layout = tunnel_half .. " half, tunnel to the " .. tunnel_direction_name .. ", belt to the " .. direction_name
        it("hops off a splitter only at the half that leads into a tunnel: " .. layout, function()
          belt_entity.destroy()
          local splitter = place_eastward("splitter", {x = BELT_POS.x, y = BELT_POS.y + 0.5})
          local tunnel_y = tunnel_half == "upper" and 0 or 1
          surface().create_entity({
            name = "underground-belt", type = "input", direction = tunnel_direction, force = "player",
            position = {x = BELT_POS.x + 1, y = BELT_POS.y + tunnel_y}
          })
          surface().create_entity({
            name = "transport-belt", direction = direction, force = "player",
            position = {x = BELT_POS.x + 1, y = BELT_POS.y + 1 - tunnel_y}
          })

          for line_index = 5, 8 do
            local is_upper = line_index <= 6
            assert.equal(is_upper ~= (tunnel_half == "upper"), rides_on_from_end(splitter, line_index), "line " .. line_index)
          end
        end)
      end
    end
  end

  it("releases belts that an old save tried to stop, and ends their rides", function()
    belt_entity.disabled_by_script = true
    local record = sit(1, rider, belt_entity)
    belt.clear_belt_ride(record)
    record.belt_ride = ({
      belt = target_ops.serialize_target(belt_entity, "belt", nil, 1), line_index = 1, half_offset = 0, progress = 0.2, last_tick = 100
    } --[[@as any]]) --[[@as BeltRide]]
    local gone = sit(2, create_rider(), belt_entity)
    belt.clear_belt_ride(gone)
    local gone_belt = place_eastward("transport-belt", {x = BELT_POS.x, y = BELT_POS.y + 2})
    gone.belt_ride = ({belt = target_ops.serialize_target(gone_belt, "belt", nil, 1)}) --[[@as BeltRide]]
    gone_belt.destroy()
    storage.squirrel_active_belt_riders = {[1] = true, [2] = true}

    belt.end_old_rides()

    assert.is_false(belt_entity.disabled_by_script)
    assert.is_nil(record.belt_ride)
    assert.is_nil(gone.belt_ride)
    assert.same({}, storage.squirrel_active_belt_riders)
    assert.equal("blocking", record.mode)
  end)

  it("prunes active-rider entries that no longer have a record", function()
    storage.squirrel_active_belt_riders[999] = true

    belt.advance_active_belt_riders(200)

    assert.is_nil(storage.squirrel_active_belt_riders[999])
  end)

  -- Runs real game ticks until the squirrel frees its place at the end of the belts.
  ---@param record SquirrelRecord
  ---@param on_finished fun()
  local function ride_to_end(record, on_finished)
    -- Only this test moves the squirrel, not the game loop.
    storage.squirrels = {}
    storage.squirrel_active_belt_riders = {}
    async(400)
    on_tick(function()
      belt.advance_belt_ride(record, record.entity, game.tick)
      if not record.belt_ride.placeholder_id then
        on_finished()
        done()
      end
    end)
  end

  it("keeps the item, the count, and the line of the target on the next belt", function()
    local next_belt = place_eastward("transport-belt", {x = BELT_POS.x + 1, y = BELT_POS.y})
    local record = sit(1, rider, belt_entity, 2)
    record.target = target_ops.serialize_target(belt_entity, "belt", "iron-plate", 3)
    record.target.line_index = 2

    ride_to_end(record, function()
      assert.equal(next_belt, record.target.entity)
      assert.equal("iron-plate", record.target.item_name)
      assert.equal(3, record.target.count)
      assert.equal(2, record.target.line_index)
    end)
  end)

  for name, place_next in pairs({
    ["leads nowhere"] = function() end,
    ["leads into a loader"] = function()
      place_eastward("loader", {x = BELT_POS.x + 1.5, y = BELT_POS.y}, "input")
    end,
    ["leads into a tunnel"] = function()
      place_eastward("underground-belt", {x = BELT_POS.x + 1, y = BELT_POS.y}, "input")
      place_eastward("underground-belt", {x = BELT_POS.x + 4, y = BELT_POS.y}, "output")
    end
  } --[[@as table<string, fun()>]]) do
    it("frees its place and ends its visit at the end of a belt that " .. name, function()
      place_next()
      local record = sit(1, rider, belt_entity)
      record.action_due_tick = game.tick + 1000

      ride_to_end(record, function()
        assert.equal(game.tick, record.action_due_tick)
        assert.equal(belt_entity, record.belt_ride.belt.entity)
        assert.equal(0, placeholder_count(belt_entity))
        assert.is_true(record.belt_ride.remaining < constants.squirrel_belt_ride_edge_distance)
      end)
    end)
  end
end)

-- The squirrel rides in the real game loop, and the tests look at it in every tick.
tags("slow_belts")
describe("squirrels.belt ride in the game loop", function()
  local player_position ---@type MapPosition

  before_each(function()
    scene.set_up(BELT_POS)
    local player = game.players[1]
    player_position = player.position
    player.teleport({x = BELT_POS.x - 12, y = BELT_POS.y}, surface())
  end)

  after_each(function()
    scene.tear_down()
    game.players[1].teleport(player_position, surface())
  end)

  local EAST, NORTH, SOUTH = defines.direction.east, defines.direction.north, defines.direction.south

  ---@class CourseBelt
  ---@field [1] number how far east of the start it lies
  ---@field [2] number how far south of the start it lies
  ---@field direction defines.direction
  ---@field name string?
  ---@field type "input"|"output"?

  -- Places the belts and puts a squirrel onto the first one.
  ---@param course CourseBelt[]
  ---@param line_index integer
  ---@param intent SquirrelIntent?
  ---@return SquirrelRecord
  ---@return LuaEntity[]
  local function start_ride(course, line_index, intent)
    local belts = {} ---@type LuaEntity[]
    for index, part in ipairs(course) do
      belts[index] = surface().create_entity({
        name = part.name or "transport-belt",
        position = {x = BELT_POS.x + part[1], y = BELT_POS.y + part[2]},
        direction = part.direction,
        type = part.type,
        force = "player"
      }) --[[@as LuaEntity]]
    end
    local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, {x = BELT_POS.x, y = BELT_POS.y + 2}, game.tick)
    local record = storage.squirrels[squirrel_id]
    record.intent = intent or "inspect"
    record.target = target_ops.serialize_target(belts[1], "belt", "iron-plate", 1) --[[@as SquirrelTarget]]
    record.target.line_index = line_index
    belt_theft.start_belt_block(record, record.entity, belts[1] --[[@as LuaEntity]], game.tick)
    return record, belts
  end

  -- Calls check in every tick with the way that the squirrel moved, until it hops off.
  ---@param record SquirrelRecord
  ---@param last_belt LuaEntity? nil when a splitter decides where the ride ends
  ---@param check fun(moved: number, belt: LuaEntity)
  local function watch_ride(record, last_belt, check)
    async(constants.squirrel_belt_inspect_duration)
    local before = record.entity.position
    local belt_under_squirrel ---@type LuaEntity
    on_tick(function()
      if not record.belt_ride then
        assert.equal(last_belt or belt_under_squirrel, belt_under_squirrel)
        done()
        return
      end
      local position = record.entity.position
      belt_under_squirrel = record.belt_ride.belt.entity
      check(math2d.position.distance(before, position), belt_under_squirrel)
      before = position
    end)
  end

  -- Positions in the game are multiples of 1/256, so a step can be a little longer than the way.
  local ROUNDING = 0.01

  ---@param course CourseBelt[]
  ---@param name string
  ---@return CourseBelt[]
  local function with_belts(course, name)
    local result = {}
    for index, part in ipairs(course) do
      result[index] = {part[1], part[2], direction = part.direction, name = name}
    end
    return result
  end

  local LEFT_CURVE = {{0, 0, direction = EAST}, {1, 0, direction = NORTH}, {1, -1, direction = NORTH}, {1, -2, direction = NORTH}}
  local RIGHT_CURVE = {{0, 0, direction = EAST}, {1, 0, direction = SOUTH}, {1, 1, direction = SOUTH}, {1, 2, direction = SOUTH}}

  for name, course in pairs({
    ["straight belts"] = {{0, 0, direction = EAST}, {1, 0, direction = EAST}, {2, 0, direction = EAST}, {3, 0, direction = EAST}},
    ["a curve to the left"] = LEFT_CURVE,
    ["a curve to the right"] = RIGHT_CURVE,
    ["fast belts with a curve"] = with_belts(LEFT_CURVE, "fast-transport-belt"),
    ["express belts with a curve"] = with_belts(RIGHT_CURVE, "express-transport-belt"),
    ["belts that become faster"] = {
      {0, 0, direction = EAST}, {1, 0, direction = EAST},
      {2, 0, direction = EAST, name = "express-transport-belt"}, {3, 0, direction = EAST, name = "express-transport-belt"}
    }
  } --[[@as table<string, CourseBelt[]>]]) do
    for line_index, lane in ipairs({"left", "right"}) do
      it("moves smoothly over " .. name .. " on the " .. lane .. " lane", function()
        local record, belts = start_ride(course, line_index)

        watch_ride(record, belts[#belts], function(moved, belt_under_squirrel)
          local speed = belt_under_squirrel.prototype.belt_speed --[[@as number]]
          assert.is_true(moved <= speed + ROUNDING, "moved " .. moved .. " tiles in one tick")
          assert.equal(belt_under_squirrel.direction / 16, record.entity.orientation)
          local distance = math2d.position.distance(record.entity.position, record.belt_ride.position)
          assert.is_true(distance < 0.11, distance .. " tiles away from its place")
        end)
      end)
    end
  end

  for name, case in pairs({
    ["through a splitter"] = {
      has_two_ends = true,
      line_index = 1,
      {0, 0, direction = EAST}, {1, 0.5, direction = EAST, name = "splitter"},
      {2, 1, direction = EAST}, {2, 0, direction = EAST}
    },
    ["through a splitter to the only half that leads on"] = {
      line_index = 1,
      {0, 0, direction = EAST}, {1, 0.5, direction = EAST, name = "splitter"}, {2, 1, direction = EAST}
    },
    ["into the side of another belt"] = {
      line_index = 2,
      {0, 0, direction = EAST}, {1, -1, direction = SOUTH}, {1, 0, direction = SOUTH}, {1, 1, direction = SOUTH}
    }
  }) do
    it("moves without a jump " .. name, function()
      local record, belts = start_ride(case, case.line_index)
      local last_belt = not case.has_two_ends and belts[#belts] or nil

      watch_ride(record, last_belt, function(moved, belt_under_squirrel)
        -- Between two steps of the ride, the game also carries the squirrel along with the belt.
        local limit = belt_under_squirrel.prototype.belt_speed * (constants.squirrel_belt_ride_catch_up + 1) + ROUNDING
        assert.is_true(moved <= limit, "moved " .. moved .. " tiles in one tick")
      end)
    end)
  end

  local ENTRANCE = {2, 0, direction = EAST, name = "underground-belt", type = "input"}
  local EXIT = {5, 0, direction = EAST, name = "underground-belt", type = "output"}

  for name, course in pairs({
    ["a belt"] = {{0, 0, direction = EAST}, {1, 0, direction = EAST}, ENTRANCE, EXIT},
    ["an express belt"] = {{1, 0, direction = EAST, name = "express-transport-belt"}, ENTRANCE, EXIT},
    ["a splitter"] = {{0, 0, direction = EAST}, {1, 0.5, direction = EAST, name = "splitter"}, ENTRANCE, EXIT},
    ["a belt when the tunnel has no exit"] = {{0, 0, direction = EAST}, {1, 0, direction = EAST}, ENTRANCE},
    ["a belt that leads into the side of an exit"] = {{5, -2, direction = SOUTH}, {5, -1, direction = SOUTH}, EXIT}
  } --[[@as table<string, CourseBelt[]>]]) do
    for intent, mode_after in pairs({inspect = "roam", steal = "retreat"} --[[@as table<SquirrelIntent, SquirrelMode>]]) do
      it("hops off before an underground belt from " .. name .. " with the intent " .. intent, function()
        local record, belts = start_ride(course, 1, intent)
        for _, part in ipairs(belts) do
          for line_index = 1, part.get_max_transport_line_index() do
            part.get_transport_line(line_index --[[@as defines.transport_line]]).insert_at_back({name = "iron-plate", count = 1})
          end
        end

        async(constants.squirrel_belt_inspect_duration - 60)
        on_tick(function()
          if record.belt_ride then
            assert.are_not.equal("underground-belt", record.belt_ride.belt.entity.type)
            return
          end
          assert.equal(mode_after, record.mode)
          assert.equal(intent == "steal", record.carrying ~= nil)
          done()
        end)
      end)
    end
  end

  it("stops while a circuit condition stops the belt, and rides on without a jump", function()
    local record, belts = start_ride({{0, 0, direction = EAST}, {1, 0, direction = EAST}, {2, 0, direction = EAST}}, 1)
    local stopped_belt = belts[2] --[[@as LuaEntity]]
    local combinator = surface().create_entity({
      name = "constant-combinator", position = {x = BELT_POS.x + 1, y = BELT_POS.y + 3}, force = "player"
    }) --[[@as LuaEntity]]
    local red = defines.wire_connector_id.circuit_red
    local belt_connector = stopped_belt.get_wire_connector(red, true) --[[@as LuaWireConnector]]
    assert.is_true(belt_connector.connect_to(combinator.get_wire_connector(red, true) --[[@as LuaWireConnector]]))
    local behavior = stopped_belt.get_or_create_control_behavior() --[[@as LuaTransportBeltControlBehavior]]
    behavior.circuit_condition = {comparator = ">", first_signal = {type = "virtual", name = "signal-A"}, constant = 0}
    behavior.circuit_enable_disable = true

    ---@return MapPosition
    local function squirrel_position()
      return record.entity.position
    end

    async(200)
    after_ticks(60, function()
      local place = squirrel_position()
      assert.equal(belts[1], record.belt_ride.belt.entity)

      after_ticks(30, function()
        assert.same(place, squirrel_position())
        behavior.circuit_enable_disable = false

        watch_ride(record, belts[3] --[[@as LuaEntity]], function(moved)
          assert.is_true(moved <= stopped_belt.prototype.belt_speed + ROUNDING, "moved " .. moved .. " tiles in one tick")
        end)
      end)
    end)
  end)
end)
