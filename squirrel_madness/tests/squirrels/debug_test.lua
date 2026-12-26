-- Behavioral tests for scripts/squirrels/debug.lua. Most tests call the debug
-- functions of the squirrels package on real squirrels, belts and stashes.
-- The rest install the submodule with stubs for the hub functions, to control
-- what the squirrel finds or to reach a failure that the real hub never causes.

local constants = require("scripts.constants")
local debug_module = require("scripts.squirrels.debug")
local squirrels = require("scripts.squirrels.module")
local state_ops = require("scripts.squirrels.state")
local storage_lib = require("scripts.storage")

local ORIGIN = {x = -5200, y = 5200}
local REGION_X, REGION_Y = -82, 81
local BELT_POSITION = {x = -5189.5, y = 5200.5}
-- The nine chunks around ORIGIN.
local AREA = {
  left_top = {x = ORIGIN.x - 48, y = ORIGIN.y - 48},
  right_bottom = {x = ORIGIN.x + 48, y = ORIGIN.y + 48}
}
-- No surface has these indexes: one is below and one is above every real index.
local LOWER_SURFACE_INDEX = 0
local OTHER_SURFACE_INDEX = 9999
local TICK = 100000
-- A region without trees has a high habitat pressure once it is recomputed. Before that it is "calm".
local TREELESS_STATE = "mischievous"

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function clear_area()
  for _, entity in ipairs(surface().find_entities_filtered({area = AREA})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

-- Takes the mod's storage away and returns it. Keys with "__" belong to FactorioTest.
---@return table
local function take_storage()
  local taken = {}
  for key, value in pairs(storage) do
    if key:sub(1, 2) ~= "__" then
      taken[key] = value
      storage[key] = nil
    end
  end
  return taken
end

---@param saved table
local function put_storage(saved)
  take_storage()
  for key, value in pairs(saved) do
    storage[key] = value
  end
end

---@param name string
---@param position MapPosition
---@param force string?
---@return LuaEntity
local function create_entity(name, position, force)
  local entity = surface().create_entity({
    name = name,
    position = position,
    force = force or "player",
    direction = defines.direction.east
  })
  assert.is_not_nil(entity)
  ---@cast entity -?
  return entity
end

---@param name string?
---@param items {name: string, count: integer}[]?
---@return LuaEntity
local function create_belt(name, items)
  local belt = create_entity(name or "transport-belt", BELT_POSITION)
  for line_index, stack in ipairs(items or {}) do
    local line = line_index == 1 and defines.transport_line.left_line or defines.transport_line.right_line
    for slot = 1, stack.count do
      assert.is_true(belt.get_transport_line(line).insert_at((slot - 1) * 0.25, {name = stack.name, count = 1}))
    end
  end
  return belt
end

---@param belt LuaEntity
---@param item_name string
---@return integer
local function belt_item_count(belt, item_name)
  local count = 0
  for line_index = 1, belt.get_max_transport_line_index() do
    count = count + belt.get_transport_line(line_index --[[@as defines.transport_line]]).get_item_count(item_name)
  end
  return count
end

---@param tick integer?
---@return integer
---@return SquirrelRecord
local function spawn_squirrel(tick)
  local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, ORIGIN, tick or TICK)
  local record = storage.squirrels[squirrel_id]
  assert.is_not_nil(record)
  ---@cast squirrel_id -?
  return squirrel_id, record
end

---@param record SquirrelRecord
local function let_steal(record)
  record.last_action_tick = -TICK
  state_ops.get_region_activity(surface().index, REGION_X, REGION_Y).last_theft_tick = -TICK
end

---@param expected number
---@param actual number
local function assert_near(expected, actual)
  assert.is_true(math.abs(expected - actual) < 0.01, ("expected %s, got %s"):format(expected, actual))
end

describe("squirrels.debug", function()
  local saved_storage ---@type table

  before_all(function()
    local saved = take_storage()
    storage_lib.ensure()
    surface().request_to_generate_chunks(ORIGIN, 1)
    surface().force_generate_chunk_requests()
    local tiles = {}
    for x = AREA.left_top.x, AREA.right_bottom.x - 1 do
      for y = AREA.left_top.y, AREA.right_bottom.y - 1 do
        tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
      end
    end
    surface().set_tiles(tiles, true)
    clear_area()
    put_storage(saved)
  end)

  before_each(function()
    saved_storage = take_storage()
    storage_lib.ensure()
    clear_area()
  end)

  after_each(function()
    clear_area()
    put_storage(saved_storage)
  end)

  describe("debug_spawn_squirrel", function()
    it("spawns a recorded squirrel at a free position", function()
      local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, ORIGIN, TICK)

      local record = storage.squirrels[squirrel_id] ---@type table
      assert.equal(constants.names.squirrel, record.entity.name)
      assert.equal(constants.squirrel_force_name, record.entity.force.name)
      assert.same(ORIGIN, {x = record.entity.position.x, y = record.entity.position.y})
      assert.same(ORIGIN, record.home_position)
      assert.equal(REGION_X, record.region_x)
      assert.equal(REGION_Y, record.region_y)
      assert.equal(TICK, record.next_decision_tick)
    end)

    it("uses the current tick by default", function()
      local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, ORIGIN)

      assert.equal(game.tick, storage.squirrels[squirrel_id].next_decision_tick)
    end)

    it("moves aside when the position is blocked", function()
      create_entity("wooden-chest", {x = ORIGIN.x + 0.5, y = ORIGIN.y + 0.5})
      local blocked = {x = ORIGIN.x + 0.5, y = ORIGIN.y + 0.5}

      local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, blocked, TICK)

      local entity = storage.squirrels[squirrel_id].entity ---@type LuaEntity
      local dx, dy = entity.position.x - blocked.x, entity.position.y - blocked.y
      local distance = math.sqrt((dx * dx) + (dy * dy))
      assert.is_true(distance > 0.3 and distance < 2)
    end)

    it("spawns nothing on a surface that does not exist", function()
      assert.is_nil(squirrels.debug_spawn_squirrel(OTHER_SURFACE_INDEX, ORIGIN, TICK))
      assert.same({}, storage.squirrels)
    end)
  end)

  describe("debug_clear_surface", function()
    it("removes only the squirrels of the given surface", function()
      local first_id, first = spawn_squirrel()
      local second_id, second = spawn_squirrel()
      local lower_id, lower = spawn_squirrel()
      lower.surface_index = LOWER_SURFACE_INDEX
      local other_id, other = spawn_squirrel()
      other.surface_index = OTHER_SURFACE_INDEX
      local first_entity, second_entity = first.entity, second.entity

      assert.equal(2, squirrels.debug_clear_surface(surface().index))

      assert.is_false(first_entity.valid)
      assert.is_false(second_entity.valid)
      assert.is_nil(storage.squirrels[first_id])
      assert.is_nil(storage.squirrels[second_id])
      assert.is_true(storage.squirrels[lower_id].entity.valid)
      assert.is_true(storage.squirrels[other_id].entity.valid)
    end)

    it("removes the squirrels of all surfaces when no surface is given", function()
      spawn_squirrel()
      local _, other = spawn_squirrel()
      other.surface_index = OTHER_SURFACE_INDEX

      assert.equal(2, squirrels.debug_clear_surface())
      assert.same({}, storage.squirrels)
    end)

    it("removes the record of a vanished squirrel without counting it", function()
      local _, record = spawn_squirrel()
      record.entity.destroy()

      assert.equal(0, squirrels.debug_clear_surface(surface().index))
      assert.same({}, storage.squirrels)
    end)
  end)

  describe("debug_force_belt_sit", function()
    it("puts the squirrel on the belt to inspect it", function()
      create_belt()
      local squirrel_id, record = spawn_squirrel()

      local snapshot = squirrels.debug_force_belt_sit(surface().index, squirrel_id, BELT_POSITION, TICK)

      assert.equal(squirrel_id, snapshot.squirrel_id)
      assert.equal("blocking", snapshot.mode)
      assert.equal("inspect", snapshot.intent)
      assert.is_true(snapshot.belt_riding)
      assert.equal(constants.names.squirrel_sitting, snapshot.entity_name)
      assert_near(BELT_POSITION.x - 0.35, snapshot.position.x)
      assert_near(BELT_POSITION.y - 0.14, snapshot.position.y)
      assert.equal(1, squirrels.debug_belt_block_count(surface().index, BELT_POSITION))
      assert.equal(TICK + constants.squirrel_belt_inspect_duration, record.blocking_until_tick)
    end)

    it("uses the current tick by default", function()
      create_belt()
      local squirrel_id, record = spawn_squirrel()

      squirrels.debug_force_belt_sit(surface().index, squirrel_id, BELT_POSITION)

      assert.equal(game.tick + constants.squirrel_belt_inspect_duration, record.blocking_until_tick)
    end)

    it("inspects the item that the squirrel stole last", function()
      create_belt("transport-belt", {{name = "iron-plate", count = 1}, {name = "copper-plate", count = 1}})

      for _, item_name in ipairs({"iron-plate", "copper-plate"}) do
        local squirrel_id, record = spawn_squirrel()
        record.last_loot_name = item_name
        squirrels.debug_force_belt_sit(surface().index, squirrel_id, BELT_POSITION, TICK)
        assert.equal(item_name, record.target.item_name)
      end
    end)
  end)

  describe("debug_force_single_belt_grab", function()
    it("takes the items from the belt and stays on it", function()
      local belt = create_belt("transport-belt", {{name = "iron-plate", count = 3}})
      local squirrel_id, record = spawn_squirrel()
      let_steal(record)

      local snapshot = squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK)

      assert.equal(squirrel_id, snapshot.squirrel_id)
      assert.same({name = "iron-plate", count = 3}, snapshot.carrying)
      assert.is_true(snapshot.render_sprite)
      assert.equal(0, belt_item_count(belt, "iron-plate"))
      assert.equal("blocking", snapshot.mode)
      assert.equal("steal", snapshot.intent)
      assert.is_true(snapshot.belt_riding)
      assert_near(BELT_POSITION.x - 0.35, snapshot.position.x)
      assert_near(BELT_POSITION.y - 0.14, snapshot.position.y)
      assert.equal(TICK, record.last_action_tick)
      assert.equal(TICK + constants.squirrel_belt_block_duration, record.blocking_until_tick)
    end)

    it("uses the current tick by default", function()
      create_belt("transport-belt", {{name = "iron-plate", count = 3}})
      local squirrel_id, record = spawn_squirrel()
      let_steal(record)

      squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION)

      assert.equal(game.tick, record.last_action_tick)
    end)

    it("takes the item that the squirrel stole last", function()
      create_belt("transport-belt", {{name = "iron-plate", count = 1}, {name = "copper-plate", count = 1}})

      for _, item_name in ipairs({"copper-plate", "iron-plate"}) do
        local squirrel_id, record = spawn_squirrel()
        let_steal(record)
        record.last_loot_name = item_name
        local snapshot = squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK)
        assert.equal(item_name, snapshot.carrying.name)
      end
    end)

    it("does nothing on an empty belt", function()
      create_belt()
      local squirrel_id, record = spawn_squirrel()

      assert.is_nil(squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK))
      assert.equal("idle", record.mode)
      assert.equal(0, squirrels.debug_belt_block_count(surface().index, BELT_POSITION))
    end)
  end)

  for _, name in ipairs({"debug_force_belt_sit", "debug_force_single_belt_grab"}) do
    describe(name .. " on any belt", function()
      for _, belt_name in ipairs({"transport-belt", "underground-belt", "splitter"}) do
        it("works on this belt type: " .. belt_name, function()
          local belt = create_belt(belt_name, {{name = "iron-plate", count = 1}})
          local squirrel_id, record = spawn_squirrel()
          let_steal(record)

          local snapshot = squirrels[name](surface().index, squirrel_id, belt.position, TICK)

          assert.is_true(snapshot.belt_riding)
          assert.equal(belt, record.target.entity)
        end)
      end

      it("returns nil without a surface, a squirrel or a belt", function()
        create_belt("transport-belt", {{name = "iron-plate", count = 1}})
        create_entity("wooden-chest", {x = BELT_POSITION.x, y = BELT_POSITION.y + 4})
        local squirrel_id, record = spawn_squirrel()
        let_steal(record)
        local index = surface().index

        assert.is_nil(squirrels[name](OTHER_SURFACE_INDEX, squirrel_id, BELT_POSITION, TICK))
        assert.is_nil(squirrels[name](index, squirrel_id + 1, BELT_POSITION, TICK))
        assert.is_nil(squirrels[name](index, squirrel_id, {x = BELT_POSITION.x, y = BELT_POSITION.y + 4}, TICK))
        assert.equal("idle", record.mode)

        record.entity.destroy()
        assert.is_nil(squirrels[name](index, squirrel_id, BELT_POSITION, TICK))
      end)
    end)
  end

  describe("debug_belt_block_count", function()
    for _, belt_name in ipairs({"transport-belt", "underground-belt", "splitter"}) do
      it("counts the blocking squirrels on this belt type: " .. belt_name, function()
        local belt = create_belt(belt_name)
        assert.equal(0, squirrels.debug_belt_block_count(surface().index, belt.position))

        for expected = 1, 2 do
          squirrels.debug_force_belt_sit(surface().index, (spawn_squirrel()), belt.position, TICK)
          assert.equal(expected, squirrels.debug_belt_block_count(surface().index, belt.position))
        end
      end)
    end

    it("is zero without a surface or a belt", function()
      create_entity("wooden-chest", BELT_POSITION)

      assert.equal(0, squirrels.debug_belt_block_count(OTHER_SURFACE_INDEX, BELT_POSITION))
      assert.equal(0, squirrels.debug_belt_block_count(surface().index, BELT_POSITION))
    end)
  end)

  describe("debug_report", function()
    ---@param report SquirrelDebugReport
    ---@return integer[]
    local function squirrel_ids(report)
      local ids = {}
      for _, squirrel in ipairs(report.squirrels) do
        ids[#ids + 1] = squirrel.squirrel_id
      end
      return ids
    end

    ---@param report SquirrelDebugReport
    ---@return integer[]
    local function stash_ids(report)
      local ids = {}
      for _, stash in ipairs(report.stashes) do
        ids[#ids + 1] = stash.stash_id
      end
      return ids
    end

    ---@param surface_index integer
    ---@param stash_id integer
    ---@param offset number
    ---@return LuaEntity
    local function add_stash(surface_index, stash_id, offset)
      local entity = create_entity(constants.names.stash, {x = ORIGIN.x + offset + 0.5, y = ORIGIN.y + 10.5}, "neutral")
      storage.squirrel_stashes[surface_index] = storage.squirrel_stashes[surface_index] or {}
      storage.squirrel_stashes[surface_index][stash_id] = {entity = entity, region_x = 3, region_y = 4}
      return entity
    end

    it("describes an idle squirrel", function()
      local squirrel_id, record = spawn_squirrel()
      record.home_position = {x = ORIGIN.x + 7, y = ORIGIN.y - 5}

      assert.same({
        tick = TICK,
        stashes = {},
        squirrels = {
          {
            squirrel_id = squirrel_id,
            entity_name = constants.names.squirrel,
            state = "calm",
            mode = "idle",
            region_x = REGION_X,
            region_y = REGION_Y,
            belt_riding = false,
            position = ORIGIN,
            home_position = {x = ORIGIN.x + 7, y = ORIGIN.y - 5},
            last_action_tick = 0
          }
        }
      }, squirrels.debug_report(surface().index, TICK))
    end)

    it("describes a squirrel that carries stolen items on a belt", function()
      create_belt("transport-belt", {{name = "iron-plate", count = 3}})
      local squirrel_id, record = spawn_squirrel()
      let_steal(record)
      squirrels.debug_force_single_belt_grab(surface().index, squirrel_id, BELT_POSITION, TICK)
      record.stash_id = 12

      local squirrel = squirrels.debug_report(surface().index, TICK).squirrels[1]

      assert.equal(constants.names.squirrel_sitting, squirrel.entity_name)
      assert.equal("blocking", squirrel.mode)
      assert.equal("steal", squirrel.intent)
      assert.equal("iron-plate", squirrel.carrying)
      assert.equal(12, squirrel.stash_id)
      assert.is_true(squirrel.belt_riding)
      assert.equal(TICK, squirrel.last_action_tick)
    end)

    it("describes a stash with its item count", function()
      local entity = add_stash(surface().index, 8, 0)
      entity.insert({name = "iron-plate", count = 3})
      entity.insert({name = "copper-plate", count = 2})

      assert.same({
        {
          stash_id = 8,
          region_x = 3,
          region_y = 4,
          position = {x = ORIGIN.x + 0.5, y = ORIGIN.y + 10.5},
          item_count = 5
        }
      }, squirrels.debug_report(surface().index, TICK).stashes)
    end)

    it("covers one surface, or all surfaces when none is given", function()
      local first_id = spawn_squirrel()
      local second_id, second = spawn_squirrel()
      second.surface_index = OTHER_SURFACE_INDEX
      local third_id, third = spawn_squirrel()
      third.surface_index = LOWER_SURFACE_INDEX
      add_stash(surface().index, 1, 0)
      add_stash(OTHER_SURFACE_INDEX, 2, 4)
      add_stash(LOWER_SURFACE_INDEX, 3, 8)

      local own = squirrels.debug_report(surface().index)
      assert.same({first_id}, squirrel_ids(own))
      assert.same({1}, stash_ids(own))
      local all = squirrels.debug_report()
      assert.same({first_id, second_id, third_id}, squirrel_ids(all))
      assert.same({1, 2, 3}, stash_ids(all))
      assert.equal(game.tick, all.tick)
    end)

    it("lists squirrels and stashes by id", function()
      local _, record = spawn_squirrel()
      storage.squirrels = {}
      -- Factorio visits ids above 1024 in the order they were added.
      for offset, id in ipairs({5004, 5003, 5002, 5001}) do
        storage.squirrels[id] = record
        add_stash(surface().index, id, offset * 3)
      end

      local report = squirrels.debug_report(surface().index)
      assert.same({5001, 5002, 5003, 5004}, squirrel_ids(report))
      assert.same({5001, 5002, 5003, 5004}, stash_ids(report))
    end)

    it("leaves out squirrels and stashes that vanished", function()
      local _, record = spawn_squirrel()
      record.entity.destroy()
      add_stash(surface().index, 1, 0).destroy()

      assert.same({squirrels = {}, stashes = {}, tick = TICK}, squirrels.debug_report(surface().index, TICK))
    end)

    it("works before any stash storage exists", function()
      storage.squirrel_stashes = nil

      assert.same({}, squirrels.debug_report(surface().index).stashes)
    end)
  end)

  describe("debug_state_for_position", function()
    it("recomputes the region first", function()
      assert.equal(TREELESS_STATE, squirrels.debug_state_for_position(surface().index, ORIGIN, TICK))
    end)

    it("tells the state of the region at the position", function()
      state_ops.get_region_activity(surface().index, REGION_X, REGION_Y).grief_until_tick = TICK + 1
      local next_region = {x = ORIGIN.x + constants.region_tile_span, y = ORIGIN.y}

      assert.equal("grieving", squirrels.debug_state_for_position(surface().index, ORIGIN, TICK))
      assert.are_not.equal("grieving", squirrels.debug_state_for_position(surface().index, next_region, TICK))
    end)

    it("tells the state at the given tick, or at the current tick", function()
      local activity = state_ops.get_region_activity(surface().index, REGION_X, REGION_Y)
      activity.grief_until_tick = game.tick + 100

      assert.equal("grieving", squirrels.debug_state_for_position(surface().index, ORIGIN))
      assert.equal(TREELESS_STATE, squirrels.debug_state_for_position(surface().index, ORIGIN, game.tick + 100))
    end)
  end)

  describe("debug_item_desirability", function()
    it("scores an item, and gives zero for an unknown one", function()
      assert.equal(35, squirrels.debug_item_desirability("iron-plate"))
      assert.equal(0, squirrels.debug_item_desirability("no-such-item"))
    end)
  end)

  describe("debug_target_for_squirrel", function()
    local LOCAL_TARGET = {target_type = "belt", item_name = "coal", count = 2, position = {x = 1, y = 2}, score = 9}
    local EXCURSION_TARGET = {target_type = "chest", item_name = "wood", count = 3, position = {x = 3, y = 4}, score = 8}
    local LOCAL_REPORT = {target_type = "belt", item_name = "coal", count = 2, position = {x = 1, y = 2}}
    local EXCURSION_REPORT = {target_type = "chest", item_name = "wood", count = 3, position = {x = 3, y = 4}}

    ---@param local_target table?
    ---@param excursion_target table?
    ---@return SquirrelTargetReport?
    local function report_targets(local_target, excursion_target)
      local squirrel_id = spawn_squirrel()
      local deps = ({
        find_local_target = function()
          return local_target, local_target and "steal"
        end,
        find_excursion_target = function()
          return excursion_target, excursion_target and "inspect"
        end
      }) --[[@as SquirrelDebugDeps]]
      return debug_module.install(deps).debug_target_for_squirrel(squirrel_id, TICK)
    end

    it("prefers the nearby target over the excursion target", function()
      assert.same({
        state = TREELESS_STATE,
        local_target = LOCAL_REPORT,
        local_intent = "steal",
        excursion_target = EXCURSION_REPORT,
        excursion_intent = "inspect",
        chosen_target = LOCAL_REPORT
      }, report_targets(LOCAL_TARGET, EXCURSION_TARGET))
    end)

    it("chooses the excursion target when nothing is nearby", function()
      assert.same({
        state = TREELESS_STATE,
        excursion_target = EXCURSION_REPORT,
        excursion_intent = "inspect",
        chosen_target = EXCURSION_REPORT
      }, report_targets(nil, EXCURSION_TARGET))
    end)

    it("reports only the state when there is no target", function()
      assert.same({state = TREELESS_STATE}, report_targets(nil, nil))
    end)

    it("finds a real belt near the squirrel in the recomputed region state", function()
      create_belt("transport-belt", {{name = "automation-science-pack", count = 1}})
      local squirrel_id = spawn_squirrel()

      local result = squirrels.debug_target_for_squirrel(squirrel_id, TICK)

      local expected = {
        target_type = "belt",
        item_name = "automation-science-pack",
        count = 1,
        position = BELT_POSITION
      }
      assert.equal(TREELESS_STATE, result.state)
      assert.same(expected, result.local_target)
      assert.same(expected, result.excursion_target)
      assert.same(expected, result.chosen_target)
    end)

    it("uses the given tick, or the current tick", function()
      local squirrel_id = spawn_squirrel()
      local activity = state_ops.get_region_activity(surface().index, REGION_X, REGION_Y)
      activity.grief_until_tick = game.tick + 100

      assert.equal("grieving", squirrels.debug_target_for_squirrel(squirrel_id).state)
      assert.equal(TREELESS_STATE, squirrels.debug_target_for_squirrel(squirrel_id, game.tick + 100).state)
    end)

    it("returns nil for an unknown or vanished squirrel", function()
      local squirrel_id, record = spawn_squirrel()
      assert.is_nil(squirrels.debug_target_for_squirrel(squirrel_id + 1, TICK))

      record.entity.destroy()
      assert.is_nil(squirrels.debug_target_for_squirrel(squirrel_id, TICK))
    end)
  end)

  describe("debug_advance_runtime", function()
    local function install_with_tick_log()
      local ticks = {}
      local deps = ({
        on_tick = function(tick)
          ticks[#ticks + 1] = tick
        end
      }) --[[@as SquirrelDebugDeps]]
      return debug_module.install(deps), ticks
    end

    it("runs each tick after the start and reports all surfaces", function()
      local debug_ops, ticks = install_with_tick_log()
      spawn_squirrel()
      local _, other = spawn_squirrel()
      other.surface_index = OTHER_SURFACE_INDEX

      local report = debug_ops.debug_advance_runtime(3, TICK)

      assert.same({TICK + 1, TICK + 2, TICK + 3}, ticks)
      assert.equal(TICK + 3, report.tick)
      assert.equal(2, #report.squirrels)
    end)

    it("starts at the current tick by default", function()
      local debug_ops, ticks = install_with_tick_log()

      debug_ops.debug_advance_runtime(1)

      assert.same({game.tick + 1}, ticks)
    end)
  end)

  describe("a debug command that the hub cannot serve", function()
    it("spawns nothing when there is no free position", function()
      local created = false
      local deps = ({
        ensure_squirrel_force = function() return game.forces["player"] end,
        spawn_position_near_anchor = function() return nil end,
        create_record = function() created = true end
      }) --[[@as SquirrelDebugDeps]]
      local debug_ops = debug_module.install(deps)

      assert.is_nil(debug_ops.debug_spawn_squirrel(surface().index, ORIGIN, TICK))
      assert.is_false(created)
    end)

    it("leaves the squirrel alone when the belt offers no target", function()
      create_belt()
      local squirrel_id, record = spawn_squirrel()
      local deps = ({choose_belt_item = function() return nil end}) --[[@as SquirrelDebugDeps]]
      local debug_ops = debug_module.install(deps)

      assert.is_nil(debug_ops.debug_force_belt_sit(surface().index, squirrel_id, BELT_POSITION, TICK))
      assert.is_nil(record.intent)
      assert.same(ORIGIN, {x = record.entity.position.x, y = record.entity.position.y})
    end)
  end)
end)
