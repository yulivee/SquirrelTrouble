-- Behavioral tests for scripts/squirrels/belt_theft.lua: how a squirrel sits on a belt, and how a
-- theft from a belt continues and ends.

local constants = require("scripts.constants")
local belt_ops = require("scripts.squirrels.belt")
local belt_theft = require("scripts.squirrels.belt_theft")
local cooldowns = require("scripts.squirrels.cooldowns")
local excursion = require("scripts.squirrels.excursion")
local field = require("tests.squirrels.field")
local math2d = require("math2d")
local modes = require("scripts.squirrels.modes")
local movement_ops = require("scripts.squirrels.movement")
local regions = require("scripts.regions.module")
local scene = require("tests.scene")
local squirrels = require("scripts.squirrels.module")
local stash_ops = require("scripts.squirrels.stash")
local state_ops = require("scripts.squirrels.state")
local target_ops = require("scripts.squirrels.target")
local targeting = require("scripts.squirrels.targeting")
local theft_scene = require("tests.squirrels.theft_scene")

local BELT_ORIGIN = theft_scene.BELT_ORIGIN
local BELT_POSITION = theft_scene.BELT_POSITION
local TICK = theft_scene.TICK
local assert_went_home_without_theft = theft_scene.assert_went_home_without_theft
local create_belt_line = theft_scene.create_belt_line
local fell_trees = theft_scene.fell_trees
local place = theft_scene.place
local run_real_ticks = theft_scene.run_real_ticks
local spawn_forest = scene.spawn_forest
local start_theft = theft_scene.start_theft
local surface = scene.surface
local total_belt_item_count = theft_scene.total_belt_item_count
local track_entity = scene.track_entity

local function player()
  return game.players[1]
end

---@param belts LuaEntity[]
---@return number
local function total_debug_belt_block_count(belts)
  local total = 0 ---@type number

  for _, belt in ipairs(belts) do
    if belt.valid then
      total = total + remote.call(
        constants.mod_name,
        "debug_get_belt_block_count",
        surface().index,
        belt.position.x,
        belt.position.y
      )
    end
  end

  return total
end

---@param item_count integer
---@return LuaEntity
local function place_belt(item_count)
  local belt = place("transport-belt", BELT_POSITION)
  for slot = 1, item_count do
    assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at((slot - 1) * 0.25, {name = "iron-plate", count = 1}))
  end
  return belt
end

---@param belt LuaEntity
---@return integer
local function belt_count(belt)
  return belt.get_transport_line(defines.transport_line.left_line).get_item_count("iron-plate")
end

-- The base game has this quality besides "normal", so the tests need no other mod.
local QUALITY = "quality-unknown"

describe("squirrels.belt_theft", function()
  before_each(field.set_up)
  after_each(field.tear_down)

  local FIELD_TICK = field.TICK
  local at = field.at

  -- Each stack takes one place on the belt, from its end to its start.
  ---@param stacks {count: integer?, quality: string?}[]
  ---@param position MapPosition?
  ---@return LuaEntity
  local function place_plates(stacks, position)
    local belt = field.place("transport-belt", position)
    for slot, stack in ipairs(stacks) do
      local item = {name = "iron-plate", count = stack.count or 1, quality = stack.quality}
      assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at((slot - 1) * 0.25, item, item.count))
    end
    return belt
  end

  ---@param belt LuaEntity
  ---@param item_name string
  ---@return SquirrelRecord
  local function spawn_beside(belt, item_name)
    local record = field.spawn_squirrel(at(0, 2), at(-6, 0))
    record.target = target_ops.serialize_target(belt, "belt", item_name, 1)
    return record
  end

  -- A squirrel that sits on the belt and is ready for its next grab. It moves, so each grab must stop it.
  ---@param belt LuaEntity
  ---@return SquirrelRecord
  local function spawn_thief(belt)
    ---@cast belt -?
    local record = spawn_beside(belt, "iron-plate")
    belt_theft.start_belt_block(record, record.entity, belt, FIELD_TICK)
    movement_ops.move_entity(record.entity, at(3, 0))
    return record
  end

  ---@param record SquirrelRecord
  local function grab(record)
    belt_theft.perform_belt_theft(record, record.entity, FIELD_TICK)
  end

  ---@param belt LuaEntity
  ---@param quality string?
  ---@return integer
  local function plate_count(belt, quality)
    return belt.get_transport_line(defines.transport_line.left_line).get_item_count({name = "iron-plate", quality = quality or "normal"})
  end

  ---@param belt LuaEntity
  ---@return boolean
  local function is_on_cooldown(belt)
    return cooldowns.target_is_on_cooldown(belt, FIELD_TICK) == true
  end

  ---@param record SquirrelRecord
  local function assert_waits_for_next_grab(record)
    assert.equal("blocking", record.mode)
    assert.equal("steal", record.intent)
    assert.equal(FIELD_TICK + constants.squirrel_belt_grab_interval, record.action_due_tick)
    assert.equal(defines.command.stop, record.entity.commandable.command.type)
    assert.is_table(record.belt_ride)
  end

  ---@param record SquirrelRecord
  local function assert_went_home(record)
    assert.equal("roam", record.mode)
    assert.is_nil(record.belt_ride)
    assert.is_nil(record.carrying)
    assert.same(at(-6, 0), record.destination)
  end

  for _, case in ipairs({
    {name = "steal", pose = constants.names.squirrel_belt_crouching, duration = constants.squirrel_belt_block_duration, wait = 0},
    {name = "inspect", pose = constants.names.squirrel_sitting, intent = "inspect",
      duration = constants.squirrel_belt_inspect_duration, wait = constants.squirrel_belt_inspect_duration}
  }) do
    it("puts a squirrel on a belt to " .. case.name, function()
      local belt = place_plates({})
      local record = spawn_beside(belt, "iron-plate")
      record.intent = case.intent
      record.target.line_index = 2
      record.destination = at(1, 1)
      record.arrival_distance = 0.1
      record.feeder_nibbles_remaining = 2
      excursion.set_excursion_focus(record, record.target, "steal")

      local entity = belt_theft.start_belt_block(record, record.entity, belt, FIELD_TICK)

      assert.equal(entity, record.entity)
      assert.equal(case.pose, entity.name)
      assert.equal(defines.command.stop, entity.commandable.command.type)
      assert.equal("blocking", record.mode)
      assert.equal(case.name, record.intent)
      assert.equal(belt, record.target.entity)
      assert.equal("iron-plate", record.target.item_name)
      assert.equal(2, record.target.line_index)
      assert.equal(2, record.belt_ride.line_index)
      assert.equal(FIELD_TICK + case.duration, record.blocking_until_tick)
      assert.equal(FIELD_TICK + case.wait, record.action_due_tick)
      assert.equal(FIELD_TICK + constants.squirrel_decision_interval, record.next_decision_tick)
      assert.is_nil(record.destination)
      assert.is_nil(record.arrival_distance)
      assert.is_nil(record.feeder_nibbles_remaining)
      assert.is_nil(record.excursion_target)
      assert.is_nil(record.excursion_intent)
    end)
  end

  -- EmmyLua thinks that these fields still have the value that the test read before.
  ---@param record SquirrelRecord
  ---@return LuaEntity
  local function entity_of(record)
    return record.entity
  end

  ---@param record SquirrelRecord
  ---@return BeltRide?
  local function ride_of(record)
    return record.belt_ride
  end

  it("crouches, reaches, and secures loot while staying on the same ride", function()
    local belt = place_plates({{count = 3}})
    belt.direction = defines.direction.west
    local record = spawn_thief(belt)
    local ride = record.belt_ride
    local crouching = record.entity
    assert.equal(constants.names.squirrel_belt_crouching, crouching.name)
    assert.equal(0.75, crouching.orientation)
    assert.is_true(squirrels.snapshot(record.squirrel_id).belt_pose_render)

    local next_update = FIELD_TICK + constants.squirrel_update_interval
    squirrels.on_tick(next_update - 6)
    assert.equal(crouching, entity_of(record))
    squirrels.on_tick(next_update - 1)

    local reaching = record.entity
    assert.is_false(crouching.valid)
    assert.equal(constants.names.squirrel_belt_reaching, reaching.name)
    assert.equal(0.75, reaching.orientation)
    assert.equal(defines.command.stop, reaching.commandable.command.type)
    assert.equal(3, plate_count(belt))
    assert.equal(ride, ride_of(record))
    assert.equal(record.squirrel_id, squirrels.squirrel_id_for_entity(reaching))

    belt_theft.perform_belt_theft(record, reaching, next_update)

    local holding = record.entity
    assert.is_false(reaching.valid)
    assert.equal(constants.names.squirrel_belt_holding, holding.name)
    assert.equal(0.75, holding.orientation)
    assert.equal(ride, ride_of(record))
    assert.equal(3, record.carrying.count)
    assert.is_true(squirrels.snapshot(record.squirrel_id).render_sprite)
    squirrels.on_tick(next_update + 1)
    assert.equal(holding, entity_of(record))

    squirrels.on_tick(record.action_due_tick)
    assert.equal(constants.names.squirrel_belt_crouching, entity_of(record).name)
    assert.equal(0.75, entity_of(record).orientation)
    assert.equal(ride, ride_of(record))
    assert.equal(1, table_size(storage.squirrel_belt_block_counts))

    record.intent = nil -- Older belt rides can represent theft without an intent.
    squirrels.on_tick(next_update + constants.squirrel_update_interval - 1)
    assert.equal(constants.names.squirrel_belt_reaching, entity_of(record).name)
  end)

  -- How far the squirrel sits beside the line of the item, across the direction of the belt.
  ---@param belt LuaEntity
  ---@param line_index integer
  ---@param squirrel LuaEntity
  ---@return number
  local function distance_beside_line(belt, line_index, squirrel)
    local item_position = belt.get_line_item_position(line_index --[[@as defines.transport_line]], 0)
    if belt.direction == defines.direction.north or belt.direction == defines.direction.south then
      return math.abs(squirrel.position.x - item_position.x)
    end
    return math.abs(squirrel.position.y - item_position.y)
  end

  for _, case in ipairs({
    {name = "transport-belt"},
    {name = "underground-belt", type = "input"},
    {name = "underground-belt", type = "output"},
    {name = "splitter"}
  }) do
    it("puts a squirrel beside the item on each line of the " .. case.name .. (case.type and " " .. case.type or ""), function()
      for _, direction in ipairs({"north", "east", "south", "west"}) do
        local belt = surface().create_entity({
          name = case.name, type = case.type, position = at(0, 0), direction = defines.direction[direction], force = "player"
        })
        for line_index = 1, belt.get_max_transport_line_index() do
          ---@cast belt -?
          local record = spawn_beside(belt, "iron-plate")
          record.target.line_index = line_index
          belt_theft.start_belt_block(record, record.entity, belt, FIELD_TICK)

          local label = direction .. " line " .. line_index
          assert.is_true(distance_beside_line(belt, line_index, record.entity) < 0.15, label)
          belt_ops.advance_belt_ride(record, record.entity, FIELD_TICK + 6)
          assert.is_true(distance_beside_line(belt, line_index, record.entity) < 0.15, label .. " after some ticks")
          belt_ops.clear_belt_ride(record)
          record.entity.destroy()
        end
        belt.destroy()
      end
    end)
  end

  it("rides from the right half of a splitter onto the middle of the next belt", function()
    local splitter = surface().create_entity({
      name = "splitter", position = at(0, 0.5), direction = defines.direction.east, force = "player"
    })
    local next_belt = surface().create_entity({
      name = "transport-belt", position = at(1, 1), direction = defines.direction.east, force = "player"
    })
    ---@cast splitter -?
    local record = spawn_beside(splitter, "iron-plate")
    record.target.line_index = 4
    belt_theft.start_belt_block(record, record.entity, splitter, FIELD_TICK)

    belt_ops.advance_belt_ride(record, record.entity, FIELD_TICK + 30)

    assert.equal(next_belt, record.belt_ride.belt.entity)
    assert.is_true(distance_beside_line(next_belt --[[@as LuaEntity]], 2, record.entity) < 0.15)
  end)

  it("rides onto the half of a splitter that continues the belt", function()
    for _, direction in ipairs({"north", "east", "south", "west"}) do
      for half, half_offset in pairs({left = -0.5, right = 0.5}) do
        local label = direction .. " " .. half
        local belt = surface().create_entity({
          name = "transport-belt", position = at(0, 0), direction = defines.direction[direction], force = "player"
        })
        -- The splitter lies ahead of the belt, and its other half lies beside the path of the belt.
        local ahead = ({north = {0, -1}, east = {1, 0}, south = {0, 1}, west = {-1, 0}})[direction]
        local splitter = surface().create_entity({
          name = "splitter",
          position = at(ahead[1] + ahead[2] * half_offset, ahead[2] - ahead[1] * half_offset),
          direction = defines.direction[direction],
          force = "player"
        })
        ---@cast belt -?
        local record = spawn_beside(belt, "iron-plate")
        record.target.line_index = 2
        belt_theft.start_belt_block(record, record.entity, belt, FIELD_TICK)

        belt_ops.advance_belt_ride(record, record.entity, FIELD_TICK + 30)

        assert.equal(splitter, record.belt_ride.belt.entity, label)
        assert.is_true(distance_beside_line(belt, 2, record.entity) < 0.15, label)
        belt_ops.clear_belt_ride(record)
        record.entity.destroy()
        splitter.destroy()
        belt.destroy()
      end
    end
  end)

  for turn, quarter_turns in pairs({left = -1, right = 1}) do
    it("faces the way the belt moves, also after a curve to the " .. turn, function()
      local directions = {"north", "east", "south", "west"}
      for index, direction in ipairs(directions) do
        local direction_after = directions[(index - 1 + quarter_turns) % 4 + 1]
        local label = direction .. " to " .. direction_after
        local belt = surface().create_entity({
          name = "transport-belt", position = at(0, 0), direction = defines.direction[direction], force = "player"
        })
        local ahead = ({north = {0, -1}, east = {1, 0}, south = {0, 1}, west = {-1, 0}})[direction]
        local curve = surface().create_entity({
          name = "transport-belt",
          position = at(ahead[1], ahead[2]),
          direction = defines.direction[direction_after],
          force = "player"
        })
        ---@cast belt -?
        local record = spawn_beside(belt, "iron-plate")
        belt_theft.start_belt_block(record, record.entity, belt, FIELD_TICK)
        assert.equal(defines.direction[direction] / 16, record.entity.orientation, label .. " before the curve")

        belt_ops.advance_belt_ride(record, record.entity, FIELD_TICK + 30)

        assert.equal(curve, record.belt_ride.belt.entity, label)
        assert.equal(defines.direction[direction_after] / 16, record.entity.orientation, label .. " after the curve")
        belt_ops.clear_belt_ride(record)
        record.entity.destroy()
        curve.destroy()
        belt.destroy()
      end
    end)
  end

  it("lets a squirrel go home after an inspection and leave the belt alone for a while", function()
    local belt = place_plates({{}})
    local record = spawn_thief(belt)

    belt_theft.finish_belt_inspection(record, record.entity, FIELD_TICK)

    assert_went_home(record)
    assert.is_true(is_on_cooldown(belt))
  end)

  it("lets a squirrel go home when the belt that it inspects is gone", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    belt.destroy()

    belt_theft.finish_belt_inspection(record, record.entity, FIELD_TICK)

    assert_went_home(record)
  end)

  it("takes nothing when another squirrel of the region stole first", function()
    local belt = place_plates({{}})
    local record = spawn_thief(belt)
    state_ops.get_region_activity(record.surface_index, record.region_x, record.region_y).last_theft_tick = FIELD_TICK - 1

    grab(record)

    assert_went_home(record)
    assert.equal(1, plate_count(belt))
    assert.is_false(is_on_cooldown(belt))
  end)

  it("puts a belt that a feeder now protects on cooldown and visits the feeder", function()
    local belt = place_plates({{}})
    local record = spawn_thief(belt)
    field.place_filled(constants.names.feeder, constants.names.nut, constants.stocked_feeder_threshold, at(4, 0))

    grab(record)

    assert.equal("feed", record.intent)
    assert.is_true(is_on_cooldown(belt))
  end)

  it("takes at most the amount of one grab, and only the first grab starts the wait for the next theft", function()
    local belt = place_plates({{count = 4}, {count = 4}})
    local record = spawn_thief(belt)

    grab(record)

    assert.equal(constants.squirrel_belt_grab_amount, record.carrying.count)
    assert.equal(8 - constants.squirrel_belt_grab_amount, plate_count(belt))
    assert.equal(FIELD_TICK, record.last_action_tick)
    assert_waits_for_next_grab(record)

    record.last_action_tick = FIELD_TICK - 1
    grab(record)

    assert.equal(8, record.carrying.count)
    assert.equal(FIELD_TICK - 1, record.last_action_tick)
    assert_waits_for_next_grab(record)
  end)

  it("ends with the loot of the last grab when the time is over", function()
    local belt = place_plates({{}})
    local record = spawn_thief(belt)
    record.blocking_until_tick = FIELD_TICK

    grab(record)

    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(is_on_cooldown(belt))
  end)

  it("walks to a near belt when the item is gone, and takes nothing from there on the way", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    local near_belt = place_plates({{}}, at(0, 5))

    grab(record)

    assert.equal("approach", record.mode)
    assert.equal("steal", record.intent)
    assert.equal(near_belt, record.target.entity)
    assert.equal("iron-plate", record.target.item_name)
    assert.same(near_belt.position, record.destination)
    assert.equal(defines.command.go_to_location, record.entity.commandable.command.type)
    assert.is_nil(record.belt_ride)
    assert.is_nil(record.carrying)
    assert.equal(1, plate_count(near_belt))
  end)

  it("reaches into a tunnel beside its belt when the item is gone, and stays where it sits", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    local tunnel = surface().create_entity({name = "underground-belt", type = "input", position = at(1, 0), force = "player"})
    ---@cast tunnel -?
    assert.is_true(tunnel.get_transport_line(defines.transport_line.left_line).insert_at_back({name = "iron-plate", count = 1}))

    grab(record)

    assert.equal(tunnel, record.target.entity)
    assert_waits_for_next_grab(record)
    assert.equal(belt, record.belt_ride.belt.entity)

    grab(record)

    assert.equal(1, record.carrying.count)
    assert.equal(0, plate_count(tunnel))
  end)

  it("reaches once more into a tunnel beside its belt when the time is over", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    record.carrying = {name = "iron-plate", count = 1, quality = "normal"}
    record.blocking_until_tick = FIELD_TICK
    local tunnel = surface().create_entity({name = "underground-belt", type = "input", position = at(1, 0), force = "player"})
    ---@cast tunnel -?
    assert.is_true(tunnel.get_transport_line(defines.transport_line.left_line).insert_at_back({name = "iron-plate", count = 1}))

    grab(record)
    assert_waits_for_next_grab(record)
    grab(record)

    assert.equal(2, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)

  it("brings its loot home instead of walking to a near belt when the time is over", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    record.carrying = {name = "iron-plate", count = 1, quality = "normal"}
    record.blocking_until_tick = FIELD_TICK
    place_plates({{}}, at(0, 5))

    grab(record)

    assert.equal("retreat", record.mode)
    assert.is_true(is_on_cooldown(belt))
  end)

  it("ends when a near belt has only another quality than the loot", function()
    local belt = place_plates({})
    local record = spawn_thief(belt)
    record.carrying = {name = "iron-plate", count = 1, quality = "normal"}
    place_plates({{quality = QUALITY}}, at(0, 5))

    grab(record)

    assert.equal("retreat", record.mode)
    assert.is_true(is_on_cooldown(belt))
  end)

  it("takes only normal items when the loot has no quality", function()
    local belt = place_plates({{quality = QUALITY}, {quality = "normal"}})
    local record = spawn_thief(belt)
    record.carrying = {name = "iron-plate", count = 1}

    grab(record)

    assert.same({name = "iron-plate", count = 2, quality = "normal"}, record.carrying)

    record.carrying = {name = "iron-plate", count = 2}
    grab(record)

    assert.equal(1, plate_count(belt, QUALITY))
    assert.equal(2, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)
end)

describe("squirrels.belt_theft of one squirrel at a belt", function()
  local squirrel_id ---@type integer
  local record ---@type SquirrelRecord

  before_each(function()
    theft_scene.set_up()
    squirrel_id, record = theft_scene.spawn_squirrel()
  end)

  after_each(theft_scene.tear_down)

  ---@param count integer
  local function carry(count)
    record.carrying = {name = "iron-plate", count = count, quality = "normal"}
  end

  local function grab_from_belt()
    assert.is_table(squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK))
  end

  it("ends when the squirrel carries a full stack, and starts no new wait", function()
    local belt = place_belt(4)
    carry(prototypes.item["iron-plate"].stack_size - 3)

    grab_from_belt()

    assert.equal(1, belt_count(belt))
    assert.equal(prototypes.item["iron-plate"].stack_size, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
    -- The wait began with the first grab of this theft.
    assert.is_true(cooldowns.theft_is_available(record, TICK))
  end)

  it("takes nothing when the squirrel already carries a full stack", function()
    local belt = place_belt(4)
    carry(prototypes.item["iron-plate"].stack_size)

    grab_from_belt()

    assert.equal(4, belt_count(belt))
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
  end)

  it("ends with the loot when a stocked feeder now protects the belt", function()
    local belt = place_belt(4)
    local feeder = place(constants.names.feeder, {x = BELT_POSITION.x, y = BELT_POSITION.y + 4})
    assert.equal(constants.stocked_feeder_threshold, feeder.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))
    carry(1)

    grab_from_belt()

    assert.equal(4, belt_count(belt))
    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
    assert.is_true(cooldowns.target_is_on_cooldown(belt, TICK))
  end)

  it("ends when the belt is gone", function()
    local belt = place_belt(1)
    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    belt.destroy()

    squirrels.on_tick(TICK)

    assert_went_home_without_theft(record)
  end)

  it("ends with the loot when the belt is gone", function()
    local belt = place_belt(1)
    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    carry(1)
    belt.destroy()

    squirrels.on_tick(TICK)

    assert.equal(1, record.carrying.count)
    assert.equal("retreat", record.mode)
  end)

  it("ends when the item left the belt before the first grab", function()
    local belt = place_belt(0)

    start_theft(record, "blocking", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    squirrels.on_tick(TICK)

    assert_went_home_without_theft(record)
  end)
end)

tags("slow_belts")
describe("squirrels.belt_theft in the game loop", function()
  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  it("renders both the carried item and stolen count after a belt grab", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 4, "iron-plate", 20)

    for index = 1, 8 do
      local tree = trees[index]
      if tree and tree.valid then
        regions.note_tree_loss(surface().index, tree.position, 1, game.tick)
        tree.destroy()
      end
    end

    local snapshot = remote.call(
      constants.mod_name,
      "debug_force_single_belt_grab",
      surface().index,
      squirrel_id,
      belts[1].position.x,
      belts[1].position.y
    )

    assert.is_table(snapshot)
    assert.is_table(snapshot.carrying)
    assert.is_true(snapshot.carrying.count > 0)
    assert.is_true(snapshot.render_sprite)
    assert.is_true(snapshot.render_count)
  end)

  describe("with items of another quality", function()
    ---@param item_name string
    ---@param count integer
    ---@param quality string?
    ---@return integer
    ---@return LuaEntity
    local function spawn_beside_belt(item_name, count, quality)
      local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, {x = BELT_ORIGIN.x + 6, y = BELT_ORIGIN.y}, game.tick)
      local belt = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 1, item_name, 0)[1]
      for _ = 1, count do
        assert.is_true(belt.get_transport_line(defines.transport_line.left_line).insert_at_back({name = item_name, count = 1, quality = quality}))
      end
      ---@cast squirrel_id -?
      ---@cast belt -?
      return squirrel_id, belt
    end

    it("keeps the quality of an item that it takes from a belt", function()
      local squirrel_id, belt = spawn_beside_belt("iron-plate", 1, QUALITY)

      squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, belt.position, game.tick)

      assert.same({name = "iron-plate", count = 1, quality = QUALITY}, storage.squirrels[squirrel_id].carrying)
      assert.equal(0, total_belt_item_count({belt}, "iron-plate"))
    end)

    it("does not mix qualities, and goes home when the belt has only another quality", function()
      local squirrel_id, belt = spawn_beside_belt("iron-plate", 1, "normal")
      storage.squirrels[squirrel_id].carrying = {name = "iron-plate", count = 1, quality = QUALITY}

      local snapshot = squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, belt.position, game.tick)

      assert.same({name = "iron-plate", count = 1, quality = QUALITY}, storage.squirrels[squirrel_id].carrying)
      assert.equal(1, total_belt_item_count({belt}, "iron-plate"))
      assert.equal("retreat", snapshot.mode)
    end)
  end)

  it("diverts nearby belt theft into feeder visits once a stocked feeder pacifies that belt area", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x + 6, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 4, "iron-plate", 40)

    for index = 1, 8 do
      local tree = trees[index]
      if tree and tree.valid then
        regions.note_tree_loss(surface().index, tree.position, 1, game.tick)
        tree.destroy()
      end
    end

    local feeder = track_entity(surface().create_entity({
      name = constants.names.feeder,
      position = {x = BELT_ORIGIN.x + 9, y = BELT_ORIGIN.y + 1},
      force = game.forces.player
    }))
    local inventory = feeder.get_inventory(defines.inventory.chest)

    assert.equal(constants.stocked_feeder_threshold, inventory.insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    }))

    local before_first_grab = total_belt_item_count(belts, "iron-plate")
    local initial = remote.call(
      constants.mod_name,
      "debug_force_single_belt_grab",
      surface().index,
      squirrel_id,
      belts[1].position.x,
      belts[1].position.y
    )
    local after_first_grab = total_belt_item_count(belts, "iron-plate")

    assert.is_table(initial)
    assert.equal("blocking", initial.mode)
    assert.equal("feed", initial.intent)
    assert.equal(before_first_grab, after_first_grab)
    assert.is_nil(initial.carrying)

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_belt_grab_interval + constants.squirrel_update_interval
    )

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    local after_runtime_count = total_belt_item_count(belts, "iron-plate")

    assert.equal(after_first_grab, after_runtime_count)
    if after then
      assert.is_false(after.mode == "blocking" and after.intent == "steal")
    end
  end)

  -- Issue #5: squirrels stole from belts although a filled feeder was nearby. These two tests
  -- let one pressured squirrel pick its own targets near a stocked belt in real game ticks,
  -- with and without a filled feeder inside the protection radius of every belt tile. The case
  -- without a feeder proves that the scenario can see theft at all.
  ---@param with_feeder boolean
  ---@param on_finished fun(initial: integer, remaining: integer, feeder: LuaEntity?, feeder_capacity: integer?)
  local function start_natural_theft_scenario(with_feeder, on_finished)
    local trees = spawn_forest(18, BELT_ORIGIN)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 18, y = BELT_ORIGIN.y}, 8, "iron-plate", 16)
    local feeder
    local feeder_capacity

    if with_feeder then
      feeder = track_entity(surface().create_entity({
        name = constants.names.feeder,
        position = {x = BELT_ORIGIN.x + 21, y = BELT_ORIGIN.y + 2},
        force = game.forces.player
      }))
      local inventory = feeder.get_inventory(defines.inventory.chest)
      feeder_capacity = #inventory * prototypes.item[constants.names.nut].stack_size
      assert.equal(feeder_capacity, inventory.insert({name = constants.names.nut, count = feeder_capacity}))
    end

    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())

    for index = 1, 8 do
      regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
      trees[index].destroy()
    end

    local initial = total_belt_item_count(belts, "iron-plate")

    assert.is_number(squirrel_id)
    assert.equal(16, initial)

    run_real_ticks(function()
      on_finished(initial, total_belt_item_count(belts, "iron-plate"), feeder, feeder_capacity)
    end)
  end

  it("lets a pressured squirrel steal from a belt that no feeder protects", function()
    start_natural_theft_scenario(false, function(initial, remaining)
      assert.is_true(remaining <= (initial - constants.squirrel_belt_grab_amount))
    end)
  end)

  it("keeps a pressured squirrel off a belt that a filled feeder protects", function()
    start_natural_theft_scenario(true, function(initial, remaining, feeder, feeder_capacity)
      assert.is_true(feeder.valid)

      local nuts = feeder.get_inventory(defines.inventory.chest).get_item_count(constants.names.nut)

      -- The squirrel was active near the belt: it ate from the feeder, which stayed stocked.
      assert.is_true(nuts < feeder_capacity)
      assert.is_true(nuts >= constants.stocked_feeder_threshold)
      assert.equal(initial, remaining)
    end)
  end)

  it("stays on belts long enough to steal a meaningful stack before retreating", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 8, "iron-plate", 16)
    fell_trees(trees, 8)
    local initial = total_belt_item_count(belts, "iron-plate")

    run_real_ticks(function()
      local missing = initial - total_belt_item_count(belts, "iron-plate")
      assert.is_true(missing >= constants.squirrel_belt_grab_amount)
      assert.equal(missing, theft_scene.stolen_total(BELT_ORIGIN, "iron-plate"))
    end)
  end)

  local function steal_far_from_home()
    local _, record = theft_scene.spawn_squirrel()
    local belt = place("transport-belt", {x = BELT_ORIGIN.x + 14.5, y = BELT_ORIGIN.y + 0.5})
    assert.is_true(belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0.5, {name = "iron-plate", count = 1}))
    assert.is_true(record.entity.teleport(belt.position))
    record.home_position = {x = BELT_ORIGIN.x, y = BELT_ORIGIN.y}
    -- The game can be younger than the wait between two thefts.
    record.last_action_tick = -constants.squirrel_action_cooldown
    state_ops.get_region_activity(record.surface_index, record.region_x, record.region_y).last_theft_tick =
      -constants.squirrel_region_action_cooldown
    start_theft(record, "approach", target_ops.serialize_target(belt, "belt", "iron-plate", 1))
    record.action_due_tick = game.tick
    return record, belt
  end

  it("empties one belt, walks to the next one, and takes the item there only when it sits on it", function()
    async(60 * 12)
    local record, belt = steal_far_from_home()
    local next_belt = place("transport-belt", {x = belt.position.x, y = belt.position.y + 5} --[[@as MapPosition]])
    assert.is_true(next_belt.get_transport_line(1 --[[@as defines.transport_line]]).insert_at(0.5, {name = "iron-plate", count = 1}))

    local walked = false
    on_tick(function()
      if belt_count(belt) == 0 and record.mode == "approach" then
        walked = true
        assert.equal(1, record.carrying.count)
        assert.equal(1, belt_count(next_belt))
      elseif belt_count(next_belt) == 0 then
        assert.is_true(walked)
        assert.equal(2, record.carrying.count)
        assert.equal(next_belt, record.belt_ride.belt.entity)
        done()
      end
    end)
  end)

  it("runs home with its loot and puts it into the stash there", function()
    async(60 * 12)
    local record, belt = steal_far_from_home()

    local stash
    on_tick(function()
      if record.mode == "retreat" then
        stash = record.target.entity
        assert.equal(1, record.carrying.count)
      elseif stash then
        assert.is_nil(record.carrying)
        assert.is_true(math2d.position.distance(belt.position, stash.position) > 10)
        assert.is_true(math2d.position.distance(record.entity.position, stash.position) <= constants.squirrel_stash_reach)
        assert.equal(1, stash.get_inventory(defines.inventory.chest).get_item_count("iron-plate"))
        done()
      end
    end)
  end)

  it("drops its loot and is free again when walls keep it away from the stash", function()
    async(60 * 12)
    local record, belt = steal_far_from_home()
    for x = -2, 2 do
      for y = -2, 2 do
        if math.max(math.abs(x), math.abs(y)) == 2 then
          place("stone-wall", {x = belt.position.x + x, y = belt.position.y + y})
        end
      end
    end

    local stash
    on_tick(function()
      if record.mode == "retreat" then
        stash = record.target.entity
      elseif stash then
        assert.equal("roam", record.mode)
        assert.is_nil(record.carrying)
        assert.equal(0, stash.get_inventory(defines.inventory.chest).get_item_count("iron-plate"))
        local dropped = surface().find_entities_filtered({name = "item-on-ground", position = belt.position, radius = 4})
        assert.equal(1, #dropped)
        assert.equal("iron-plate", dropped[1].stack.name)
        done()
      end
    end)
  end)

  it("rides belts while inspecting and releases the blocked segment afterwards", function()
    spawn_forest(18, BELT_ORIGIN)
    local squirrel_id = remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    local belts = create_belt_line({x = BELT_ORIGIN.x + 8, y = BELT_ORIGIN.y}, 8, "iron-plate", 8)

    player().teleport({x = BELT_ORIGIN.x - 10, y = BELT_ORIGIN.y}, surface())

    local initial = remote.call(constants.mod_name, "debug_force_belt_sit", surface().index, squirrel_id, belts[1].position.x, belts[1].position.y)

    assert.is_table(initial)
    assert.equal(constants.names.squirrel_sitting, initial.entity_name)
    assert.equal("blocking", initial.mode)
    assert.equal("inspect", initial.intent)
    assert.is_true(initial.belt_riding)
    assert.is_true(initial.belt_pose_render)
    assert.equal(1, total_debug_belt_block_count(belts))

    local before = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)
    remote.call(constants.mod_name, "debug_advance_squirrel_runtime", 60 * 2)
    local during = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(before)
    assert.is_table(during)
    assert.equal(constants.names.squirrel_sitting, during.entity_name)
    assert.equal("blocking", during.mode)
    assert.equal("inspect", during.intent)
    assert.is_true(during.belt_riding)
    assert.is_true(during.belt_pose_render)
    assert.is_true(during.position.x > (before.position.x + 0.5))
    assert.equal(1, total_debug_belt_block_count(belts))

    remote.call(
      constants.mod_name,
      "debug_advance_squirrel_runtime",
      constants.squirrel_belt_inspect_duration + constants.squirrel_update_interval
    )

    local after = remote.call(constants.mod_name, "debug_get_squirrel_snapshot", squirrel_id)

    assert.is_table(after)
    assert.equal(constants.names.squirrel, after.entity_name)
    assert.is_false(after.belt_riding)
    assert.is_false(after.belt_pose_render)
    assert.is_true(after.mode == "roam" or after.mode == "idle")
    assert.equal(0, total_debug_belt_block_count(belts))
  end)

  -- The squirrel walks to the belt and sits down in real game ticks. The belt leads nowhere, so the
  -- item waits at its end.
  ---@param distance number
  ---@param direction string
  ---@param line_index integer
  ---@param start fun(record: SquirrelRecord, belt: LuaEntity)?
  local function expect_squirrel_sits_at_item(distance, direction, line_index, start)
    spawn_forest(18, BELT_ORIGIN)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = BELT_ORIGIN.x + distance, y = BELT_ORIGIN.y - 4},
      direction = defines.direction[direction],
      force = "player"
    }))
    ---@cast belt -?
    assert.is_true(belt.get_transport_line(line_index --[[@as defines.transport_line]]).insert_at(0.5, {name = "iron-plate", count = 1}))
    local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, {x = BELT_ORIGIN.x, y = BELT_ORIGIN.y - 4}, game.tick)
    local record = storage.squirrels[squirrel_id]
    if start then
      start(record, belt)
    end

    async(60 * 60)
    on_tick(function()
      if not record.belt_ride then
        return
      end
      local item_position = belt.get_line_item_position(line_index --[[@as defines.transport_line]], 0)
      local other_position = belt.get_line_item_position((3 - line_index) --[[@as defines.transport_line]], 0)
      local position = record.entity.position
      local across = (direction == "north" or direction == "south") and "x" or "y"
      assert.equal(belt, record.target.entity)
      assert.is_true(
        math.abs(position[across] - item_position[across]) < math.abs(position[across] - other_position[across]),
        "the squirrel sits on the other side"
      )
      done()
    end)
  end

  -- The squirrel arrives on a roam, so it looks at the belt again and approaches it without a new decision.
  ---@param record SquirrelRecord
  ---@param belt LuaEntity
  local function start_excursion(record, belt)
    local state, report = state_ops.squirrel_state_for_region(record.surface_index, record.region_x, record.region_y, game.tick)
    record.state = state
    local focus, intent = targeting.find_excursion_target(record, state, report, game.tick, record.entity.position)
    assert.equal(belt, focus.entity)
    -- With the next roam step, squirrel 1 goes straight towards its focus and stops beside the belt.
    record.roam_step = 6
    modes.start_roam(record, record.entity, game.tick, report, focus, intent)

    local mode = "roam" ---@type SquirrelMode
    on_tick(function()
      if record.mode ~= mode then
        assert.equal(mode == "roam" and "approach" or "blocking", record.mode)
        mode = record.mode
      end
    end)
  end

  for _, direction in ipairs({"north", "east", "south", "west"}) do
    for line_index, side in ipairs({"left", "right"}) do
      it("sits at the item on the " .. side .. " side of a near belt that runs " .. direction, function()
        expect_squirrel_sits_at_item(6, direction, line_index)
      end)
    end
  end

  for line_index, side in ipairs({"left", "right"}) do
    it("sits at the item on the " .. side .. " side of a belt that it set out for on an excursion", function()
      expect_squirrel_sits_at_item(4, "east", line_index, start_excursion)
    end)
  end

  it("rate-limits belt theft per squirrel and per region", function()
    create_belt_line({x = BELT_ORIGIN.x + 12, y = BELT_ORIGIN.y - 4}, 6, "iron-plate", 40)
    create_belt_line({x = BELT_ORIGIN.x + 12, y = BELT_ORIGIN.y - 8}, 6, "copper-plate", 40)
    theft_scene.spawn_pressured_pair(BELT_ORIGIN)
    theft_scene.expect_rate_limited_thefts()
  end)

  it("lets pressured squirrels range outward and steal from nearby belts in an active forest-edge region", function()
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local trees = scene.fill_region_with_forest(coord.x, coord.y, 8)
    -- Squirrels settle at the trees farthest from the player, in the south-east
    -- corner of the region. The belts are about 20 tiles west of them.
    local belts = create_belt_line({x = BELT_ORIGIN.x + 16, y = BELT_ORIGIN.y + 32}, 8, "iron-plate", 60)
    player().teleport({x = BELT_ORIGIN.x - 18, y = BELT_ORIGIN.y}, surface())

    local function squirrels_would_steal()
      local state = remote.call(constants.mod_name, "debug_squirrel_state_at_position", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
      return state == "mischievous" or state == "agitated"
    end
    local felled = 0
    while felled < #trees and not squirrels_would_steal() do
      felled = felled + 1
      regions.note_tree_loss(surface().index, trees[felled].position, 1, game.tick)
      trees[felled].destroy()
    end
    assert.is_true(squirrels_would_steal())

    assert.is_true(
      remote.call(constants.mod_name, "debug_force_region_squirrels", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y) >= 2
    )

    local initial = total_belt_item_count(belts, "iron-plate")
    run_real_ticks(function()
      assert.is_true(total_belt_item_count(belts, "iron-plate") <= (initial - constants.squirrel_belt_grab_amount))
    end)
  end)

  it("creates a visible forest stash and deposits stolen loot into it", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    create_belt_line({x = BELT_ORIGIN.x + 10, y = BELT_ORIGIN.y}, 8, "copper-plate", 16)
    fell_trees(trees, 8)

    run_real_ticks(function()
      local stashes = surface().find_entities_filtered({area = theft_scene.square_area(BELT_ORIGIN, 64), name = constants.names.stash})
      assert.equal(1, #stashes)
      local inventory = stashes[1].get_inventory(defines.inventory.chest)
      assert.is_true(inventory.get_item_count("copper-plate") >= constants.squirrel_belt_grab_amount)

      -- An empty stash goes away as soon as no squirrel uses it.
      remote.call(constants.mod_name, "debug_clear_surface_squirrels", surface().index)
      inventory.clear()
      assert.equal(1, remote.call(constants.mod_name, "debug_cleanup_empty_stashes", surface().index))
      assert.is_false(stashes[1].valid)
    end)
  end)

  it("creates an overflow stash instead of dropping carried loot when existing stashes are full", function()
    local trees = spawn_forest(18, BELT_ORIGIN)
    remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, BELT_ORIGIN.x, BELT_ORIGIN.y)
    player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
    local coord = regions.position_to_region_coord(BELT_ORIGIN)
    local first_stash = track_entity(surface().create_entity({
      name = constants.names.stash,
      position = {x = BELT_ORIGIN.x + 3, y = BELT_ORIGIN.y + 4},
      force = "neutral"
    }))
    local second_stash = track_entity(surface().create_entity({
      name = constants.names.stash,
      position = {x = BELT_ORIGIN.x + 6, y = BELT_ORIGIN.y + 4},
      force = "neutral"
    }))
    create_belt_line({x = BELT_ORIGIN.x + 10, y = BELT_ORIGIN.y}, 8, "coal", 50)

    ---@cast first_stash -?
    ---@cast second_stash -?
    stash_ops.register_stash(first_stash, coord.x, coord.y)
    stash_ops.register_stash(second_stash, coord.x, coord.y)

    for _, stash in ipairs({first_stash, second_stash}) do
      local inventory = stash.get_inventory(defines.inventory.chest)
      assert.is_not_nil(inventory)
      assert.equal(50, inventory.insert({name = "stone", count = 50}))
      assert.equal(50, inventory.insert({name = "wood", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-ore", count = 50}))
      assert.equal(50, inventory.insert({name = "copper-ore", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-plate", count = 50}))
      assert.equal(50, inventory.insert({name = "copper-plate", count = 50}))
      assert.equal(50, inventory.insert({name = "iron-gear-wheel", count = 50}))
      assert.equal(50, inventory.insert({name = "electronic-circuit", count = 50}))
      assert.is_false(inventory.can_insert({name = "coal", count = 1}))
    end

    fell_trees(trees, 8)

    run_real_ticks(function()
      local overflow_coal = 0
      for _, stash in ipairs(surface().find_entities_filtered({area = theft_scene.square_area(BELT_ORIGIN, 64), name = constants.names.stash})) do
        if stash.unit_number ~= first_stash.unit_number and stash.unit_number ~= second_stash.unit_number then
          overflow_coal = overflow_coal + stash.get_inventory(defines.inventory.chest).get_item_count("coal")
        end
      end
      assert.is_true(overflow_coal >= constants.squirrel_belt_grab_amount)
      assert.equal(0, surface().count_entities_filtered({area = theft_scene.square_area(BELT_ORIGIN, 64), name = "item-on-ground"}))
    end)
  end)
end)
